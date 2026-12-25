import CoreImage
import ImageIO
import SelcaEngine

extension CIImage {
    var shortSide: CGFloat { min(extent.width, extent.height) }

    var movedToOrigin: CIImage {
        transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
    }

    /// 縦向きの画像の中央を、指定の比率で切り出す。
    func cropped(to aspect: AspectRatio) -> CIImage {
        let crop = aspect.crop(width: extent.width, height: extent.height)
        let rect = CGRect(
            x: (extent.minX + crop.x).rounded(),
            y: (extent.minY + crop.y).rounded(),
            width: crop.width.rounded(.down),
            height: crop.height.rounded(.down)
        )
        return cropped(to: rect).movedToOrigin
    }

    /// 90 度単位で時計回りに回す。
    func rotatedClockwise(degrees: Int) -> CIImage {
        switch degrees {
        case 90: oriented(.right).movedToOrigin
        case 180: oriented(.down).movedToOrigin
        case 270: oriented(.left).movedToOrigin
        default: self
        }
    }

    /// 長辺が `maxSide` に収まるよう縮小する。拡大はしない。
    func scaledDown(toFit maxSide: CGFloat, highQuality: Bool = true) -> CIImage {
        let scale = min(maxSide / max(extent.width, extent.height), 1)
        guard scale < 1 else { return self }
        let scaled = transformed(by: CGAffineTransform(scaleX: scale, y: scale), highQualityDownsample: highQuality)
        // 端数の画素は半透明になるので切り落とす。
        let size = CGSize(
            width: max(scaled.extent.width.rounded(.down), 1),
            height: max(scaled.extent.height.rounded(.down), 1)
        )
        return scaled.cropped(to: CGRect(origin: scaled.extent.origin, size: size)).movedToOrigin
    }

    /// ちょうど `size` の大きさにする。毎コマ使えるよう、軽い方法で縮める。
    func resized(to size: CGSize) -> CIImage {
        guard extent.size != size else { return self }
        return movedToOrigin
            .clampedToExtent()
            .transformed(by: CGAffineTransform(scaleX: size.width / extent.width, y: size.height / extent.height))
            .cropped(to: CGRect(origin: .zero, size: size))
    }

    /// 中央の正方形を、一辺 `side` に縮小する。
    func squareThumbnail(side: CGFloat) -> CIImage {
        cropped(to: .square).scaledDown(toFit: side)
    }
}
