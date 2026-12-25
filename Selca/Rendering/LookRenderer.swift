import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import SelcaEngine

/// `Look` を画像に適用する。プレビュー、サムネイル、保存のすべてがここを通るので、見たままの色で残る。
///
/// ぼかしや粒子の大きさは画像の短辺に比例させ、解像度が違っても同じ見た目にする。
final class LookRenderer: @unchecked Sendable {
    static let shared = LookRenderer()

    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CIContext(options: [.cacheIntermediates: false])

    private let lock = NSLock()
    private var cubes: [String: ColorCube] = [:]
    private var latestCube: (filterID: String, intensity: Int, data: Data)?

    /// `grainOffset` を毎フレーム変えると、プレビューの粒子がフィルムのように動く。
    func render(_ image: CIImage, with look: Look, grainOffset: CGPoint = .zero) -> CIImage {
        let effects = look.effects
        var output = image

        if effects.brightness != 0 {
            output = brighten(output, by: effects.brightness)
        }
        if effects.soft > 0 {
            output = soften(output, amount: CGFloat(effects.soft) / 100)
        }
        if let filter = look.filter, look.intensity > 0 {
            output = applyColor(output, filter: filter, intensity: look.intensity)
        }
        if effects.glow > 0 {
            output = addGlow(output, amount: CGFloat(effects.glow) / 100)
        }
        if effects.grain > 0 {
            output = addGrain(output, amount: CGFloat(effects.grain) / 100, offset: grainOffset)
        }
        return output.cropped(to: image.extent)
    }

    func jpeg(from image: CIImage) -> Data? {
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        return context.jpegRepresentation(of: image.movedToOrigin, colorSpace: colorSpace, options: [quality: 0.95])
    }

    func cgImage(from image: CIImage) -> CGImage? {
        context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: colorSpace)
    }

    // MARK: - 動画

    /// 動画用のバッファに描く。
    ///
    /// 色空間は名前で指定せず、バッファに記録した色の情報から決めさせる。`itur_709` を指定すると
    /// 再生側の解釈とガンマが食い違い、写真より明るい動画になる。
    func draw(_ image: CIImage, to buffer: CVPixelBuffer) -> Bool {
        CVBufferSetAttachments(buffer, [
            kCVImageBufferColorPrimariesKey: kCVImageBufferColorPrimaries_ITU_R_709_2,
            kCVImageBufferTransferFunctionKey: kCVImageBufferTransferFunction_ITU_R_709_2,
            kCVImageBufferYCbCrMatrixKey: kCVImageBufferYCbCrMatrix_ITU_R_709_2,
        ] as CFDictionary, .shouldPropagate)
        do {
            _ = try context.startTask(toRender: image, to: CIRenderDestination(pixelBuffer: buffer)).waitUntilCompleted()
            return true
        } catch {
            return false
        }
    }

    // MARK: - 色

    private func applyColor(_ image: CIImage, filter: PhotoFilter, intensity: Int) -> CIImage {
        let cube = CIFilter.colorCubeWithColorSpace()
        cube.inputImage = image
        cube.cubeDimension = Float(ColorCube.defaultDimension)
        cube.cubeData = cubeData(for: filter, intensity: intensity)
        cube.colorSpace = colorSpace
        return cube.outputImage ?? image
    }

    private func cubeData(for filter: PhotoFilter, intensity: Int) -> Data {
        lock.lock()
        defer { lock.unlock() }
        if let latestCube, latestCube.filterID == filter.id, latestCube.intensity == intensity {
            return latestCube.data
        }
        let cube = cubes[filter.id] ?? ColorCube(recipe: filter.recipe)
        cubes[filter.id] = cube
        let data = cube.blended(intensity: Float(intensity) / 100).data
        latestCube = (filter.id, intensity, data)
        return data
    }

    private func brighten(_ image: CIImage, by value: Int) -> CIImage {
        let filter = CIFilter.exposureAdjust()
        filter.inputImage = image
        filter.ev = Float(value) / 50 * 0.9
        return filter.outputImage ?? image
    }

    // MARK: - 質感

    /// 輪郭を残したまま、ぼかした画像を重ねてやわらかくする。
    private func soften(_ image: CIImage, amount: CGFloat) -> CIImage {
        let mix = CIFilter.dissolveTransition()
        mix.inputImage = image
        mix.targetImage = blur(image, ratio: 0.009)
        mix.time = Float(amount * 0.75)
        return mix.outputImage ?? image
    }

    /// 明るい部分だけを取り出してぼかし、光がにじんだように重ねる。
    private func addGlow(_ image: CIImage, amount: CGFloat) -> CIImage {
        let threshold: CGFloat = 0.3
        let gain = 1 / (1 - threshold)
        let extract = CIFilter.colorMatrix()
        extract.inputImage = image
        extract.rVector = CIVector(x: gain, y: 0, z: 0, w: 0)
        extract.gVector = CIVector(x: 0, y: gain, z: 0, w: 0)
        extract.bVector = CIVector(x: 0, y: 0, z: gain, w: 0)
        extract.biasVector = CIVector(x: -threshold * gain, y: -threshold * gain, z: -threshold * gain, w: 0)

        let clamp = CIFilter.colorClamp()
        clamp.inputImage = extract.outputImage
        guard let highlights = clamp.outputImage else { return image }

        let strength = amount * 0.55
        let dim = CIFilter.colorMatrix()
        dim.inputImage = blur(highlights.cropped(to: image.extent), ratio: 0.028)
        dim.rVector = CIVector(x: strength, y: 0, z: 0, w: 0)
        dim.gVector = CIVector(x: 0, y: strength, z: 0, w: 0)
        dim.bVector = CIVector(x: 0, y: 0, z: strength, w: 0)

        let screen = CIFilter.screenBlendMode()
        screen.inputImage = dim.outputImage
        screen.backgroundImage = image
        return screen.outputImage ?? image
    }

    private func addGrain(_ image: CIImage, amount: CGFloat, offset: CGPoint) -> CIImage {
        guard let noise = CIFilter.randomGenerator().outputImage else { return image }
        let scale = max(image.shortSide / 1080 * 1.5, 0.5)
        let placed = noise
            .transformed(by: CGAffineTransform(translationX: offset.x, y: offset.y))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .cropped(to: image.extent)
            .settingAlphaOne(in: image.extent)

        // 0.5 を中心にした灰色のノイズにすると、ソフトライトで全体の明るさが変わらない。
        let strength = amount * 0.6
        let gray = CIFilter.colorMatrix()
        gray.inputImage = placed
        gray.rVector = CIVector(x: strength, y: 0, z: 0, w: 0)
        gray.gVector = CIVector(x: strength, y: 0, z: 0, w: 0)
        gray.bVector = CIVector(x: strength, y: 0, z: 0, w: 0)
        let bias = 0.5 - strength / 2
        gray.biasVector = CIVector(x: bias, y: bias, z: bias, w: 0)

        let blend = CIFilter.softLightBlendMode()
        blend.inputImage = gray.outputImage
        blend.backgroundImage = image
        return blend.outputImage ?? image
    }

    private func blur(_ image: CIImage, ratio: CGFloat) -> CIImage {
        image
            .clampedToExtent()
            .applyingGaussianBlur(sigma: Double(image.shortSide * ratio))
            .cropped(to: image.extent)
    }
}
