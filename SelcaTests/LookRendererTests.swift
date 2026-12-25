import CoreImage
import SelcaEngine
import XCTest
@testable import Selca

final class LookRendererTests: XCTestCase {
    private let renderer = LookRenderer.shared
    private let skin = RGB(0.87, 0.68, 0.58)

    /// LUT の並び順や色空間を取り違えると、ここで赤と青が入れ替わったり色がずれたりする。
    func testEveryFilterMatchesItsRecipe() throws {
        for filter in PhotoFilter.all {
            for color in [skin, RGB(0.2, 0.45, 0.25), RGB(0.35, 0.6, 0.9)] {
                let output = renderer.render(solid(color), with: Look(filterID: filter.id))
                let actual = try averageColor(of: output)
                let expected = filter.recipe.apply(to: color)
                XCTAssertEqual(actual.r, expected.r, accuracy: 0.02, "\(filter.id) r")
                XCTAssertEqual(actual.g, expected.g, accuracy: 0.02, "\(filter.id) g")
                XCTAssertEqual(actual.b, expected.b, accuracy: 0.02, "\(filter.id) b")
            }
        }
    }

    func testOriginalLookKeepsColor() throws {
        let actual = try averageColor(of: renderer.render(solid(skin), with: .original))
        XCTAssertEqual(actual.r, skin.r, accuracy: 0.01)
        XCTAssertEqual(actual.g, skin.g, accuracy: 0.01)
        XCTAssertEqual(actual.b, skin.b, accuracy: 0.01)
    }

    func testIntensityChangesResultAfterCaching() throws {
        let full = try averageColor(of: renderer.render(solid(skin), with: Look(filterID: "mono", intensity: 100)))
        let none = try averageColor(of: renderer.render(solid(skin), with: Look(filterID: "mono", intensity: 0)))
        let half = try averageColor(of: renderer.render(solid(skin), with: Look(filterID: "mono", intensity: 50)))
        XCTAssertEqual(full.r, full.b, accuracy: 0.01)
        XCTAssertEqual(none.r, skin.r, accuracy: 0.01)
        XCTAssertEqual(half.r - half.b, (none.r - none.b) / 2, accuracy: 0.02)
    }

    func testEffectsKeepImageSize() {
        let image = edge(side: 300)
        for effect in Effect.allCases {
            var look = Look.original
            look.effects[effect] = effect.range.upperBound
            XCTAssertEqual(renderer.render(image, with: look).extent, image.extent, effect.rawValue)
        }
    }

    /// 粒子は質感だけを足し、写真全体の明るさは変えない。
    func testGrainKeepsAverageBrightness() throws {
        let image = solid(RGB(0.5, 0.5, 0.5), side: 400)
        let output = renderer.render(image, with: Look(effects: .init(grain: 100)))
        XCTAssertEqual(try averageColor(of: output).g, 0.5, accuracy: 0.03)
        XCTAssertGreaterThan(try spread(of: output), 0.05)
    }

    func testGlowAndSoftSpillLightIntoShadow() throws {
        let image = edge(side: 400)
        let shadow = CGRect(x: 180, y: 100, width: 16, height: 200)
        let before = try averageColor(of: image.cropped(to: shadow)).g
        for effects in [Look.Effects(glow: 100), Look.Effects(soft: 100)] {
            let after = try averageColor(of: renderer.render(image, with: Look(effects: effects)).cropped(to: shadow)).g
            XCTAssertGreaterThan(after, before + 0.02)
        }
    }

    /// 小さいプレビューと大きい保存画像で、にじみの広がりが揃うこと。
    func testEffectsLookTheSameAtAnyResolution() throws {
        let look = Look(filterID: "mallow", effects: .init(soft: 80, glow: 80))
        for position in [0.40, 0.46, 0.52, 0.60] {
            var results: [Float] = []
            for side in [300.0, 1200.0] {
                let rect = CGRect(x: side * position, y: side * 0.4, width: side * 0.02, height: side * 0.2)
                results.append(try averageColor(of: renderer.render(edge(side: side), with: look).cropped(to: rect)).g)
            }
            XCTAssertEqual(results[0], results[1], accuracy: 0.03, "\(position)")
        }
    }

    func testJPEGKeepsSizeAndColor() throws {
        let data = try XCTUnwrap(renderer.jpeg(from: solid(skin, side: 120)))
        let decoded = try XCTUnwrap(CIImage(data: data))
        XCTAssertEqual(decoded.extent.size, CGSize(width: 120, height: 120))
        XCTAssertEqual(try averageColor(of: decoded).r, skin.r, accuracy: 0.02)
    }

    // MARK: - 画像の用意と計測

    private func solid(_ color: RGB, side: CGFloat = 64) -> CIImage {
        let ciColor = CIColor(
            red: CGFloat(color.r), green: CGFloat(color.g), blue: CGFloat(color.b),
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!
        )!
        return CIImage(color: ciColor).cropped(to: CGRect(x: 0, y: 0, width: side, height: side))
    }

    /// 左が暗く、右が明るい画像。
    private func edge(side: CGFloat) -> CIImage {
        solid(RGB(0.95, 0.95, 0.95), side: side)
            .cropped(to: CGRect(x: side / 2, y: 0, width: side / 2, height: side))
            .composited(over: solid(RGB(0.1, 0.1, 0.1), side: side))
    }

    private func pixels(of image: CIImage) throws -> [UInt8] {
        let bounds = image.extent.integral
        var bytes = [UInt8](repeating: 0, count: Int(bounds.width * bounds.height) * 4)
        renderer.context.render(
            image, toBitmap: &bytes, rowBytes: Int(bounds.width) * 4, bounds: bounds,
            format: .RGBA8, colorSpace: renderer.colorSpace
        )
        return bytes
    }

    private func averageColor(of image: CIImage) throws -> RGB {
        let bytes = try pixels(of: image)
        var sums = [0, 0, 0]
        for i in stride(from: 0, to: bytes.count, by: 4) {
            for channel in 0..<3 { sums[channel] += Int(bytes[i + channel]) }
        }
        let count = Float(bytes.count / 4) * 255
        return RGB(Float(sums[0]) / count, Float(sums[1]) / count, Float(sums[2]) / count)
    }

    private func spread(of image: CIImage) throws -> Float {
        let bytes = try pixels(of: image)
        let reds = stride(from: 0, to: bytes.count, by: 4).map { bytes[$0] }
        return Float((reds.max() ?? 0) - (reds.min() ?? 0)) / 255
    }
}

final class ImageGeometryTests: XCTestCase {
    func testAspectCrop() {
        let image = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 1440, height: 1920))
        XCTAssertEqual(image.cropped(to: AspectRatio.portrait4x3).extent, CGRect(x: 0, y: 0, width: 1440, height: 1920))
        XCTAssertEqual(image.cropped(to: AspectRatio.square).extent, CGRect(x: 0, y: 0, width: 1440, height: 1440))
        XCTAssertEqual(image.cropped(to: AspectRatio.portrait16x9).extent, CGRect(x: 0, y: 0, width: 1080, height: 1920))
    }

    /// 左上に置いた目印が、時計回り 90 度で右上へ移ること。
    func testClockwiseRotation() {
        let mark = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 190, width: 10, height: 10))
        let image = mark.composited(over: CIImage(color: .blue).cropped(to: CGRect(x: 0, y: 0, width: 100, height: 200)))
        let rotated = image.rotatedClockwise(degrees: 90)
        XCTAssertEqual(rotated.extent, CGRect(x: 0, y: 0, width: 200, height: 100))
        XCTAssertEqual(red(of: rotated, at: CGPoint(x: 195, y: 95)), 255)
        XCTAssertEqual(red(of: rotated, at: CGPoint(x: 5, y: 95)), 0)
        XCTAssertEqual(red(of: image.rotatedClockwise(degrees: 180), at: CGPoint(x: 95, y: 5)), 255)
        XCTAssertEqual(red(of: image.rotatedClockwise(degrees: 270), at: CGPoint(x: 5, y: 5)), 255)
    }

    func testScaleDownNeverEnlarges() {
        let image = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 300, height: 401))
        XCTAssertEqual(image.scaledDown(toFit: 1600).extent, image.extent)
        let small = image.scaledDown(toFit: 100).extent
        XCTAssertEqual(small.origin, .zero)
        XCTAssertLessThanOrEqual(max(small.width, small.height), 100)
    }

    private func red(of image: CIImage, at point: CGPoint) -> UInt8 {
        var pixel = [UInt8](repeating: 0, count: 4)
        LookRenderer.shared.context.render(
            image, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(origin: point, size: CGSize(width: 1, height: 1)),
            format: .RGBA8, colorSpace: LookRenderer.shared.colorSpace
        )
        return pixel[0]
    }
}

@MainActor
final class PresetsTests: XCTestCase {
    func testRestoresPresets() throws {
        let name = "PresetsTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        let presets = Presets(defaults: defaults)
        XCTAssertEqual(presets.list, PresetList())

        presets.list.add(Look(filterID: "ichigo", intensity: 64, effects: .init(grain: 20, brightness: -10)))
        presets.list.add(Look(effects: .init(soft: 30)))
        XCTAssertEqual(Presets(defaults: defaults).list, presets.list)
    }

    func testSummaryTellsPresetsApart() {
        let look = Look(filterID: "snow", intensity: 70, effects: .init(glow: 40))
        XCTAssertEqual(look.shortName, "snow")
        XCTAssertEqual(look.summary, "強さ 70・にじみ 40")
        XCTAssertEqual(Look(effects: .init(grain: 25)).shortName, "粒子")
    }
}

final class PreferenceStoreTests: XCTestCase {
    func testRestoresLastLook() throws {
        let name = "PreferenceStoreTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        let store = PreferenceStore(defaults: defaults)
        XCTAssertEqual(store.load(), Preferences())

        let saved = Preferences(
            look: Look(filterID: "ichigo", intensity: 64), silent: false, microphone: false, aspect: .square, position: .back,
            silentPhotoQuality: .high, video: VideoFormat(quality: .uhd, frameRate: .fps24)
        )
        store.save(saved)
        XCTAssertEqual(store.load(), saved)
    }

    /// 項目が増える前の版で保存した設定を、更新後も失わない。
    func testKeepsSettingsSavedByOlderVersion() throws {
        var json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(
                Preferences(look: Look(filterID: "snow", intensity: 40), silent: false, aspect: .square, position: .back)
            )) as? [String: Any]
        )
        for key in ["microphone", "silentPhotoQuality", "video"] {
            XCTAssertNotNil(json.removeValue(forKey: key), key)
        }
        let restored = try JSONDecoder().decode(Preferences.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(restored.look, Look(filterID: "snow", intensity: 40))
        XCTAssertEqual(restored.position, .back)
        XCTAssertFalse(restored.silent)
        XCTAssertTrue(restored.microphone)
        XCTAssertEqual(restored.video, VideoFormat(quality: .fullHD, frameRate: .fps30))
    }
}
