import Foundation

public enum AspectRatio: String, CaseIterable, Codable, Sendable {
    case portrait4x3
    case square
    case portrait16x9

    public var label: String {
        switch self {
        case .portrait4x3: "3:4"
        case .square: "1:1"
        case .portrait16x9: "9:16"
        }
    }

    /// 縦持ちのときの 幅 ÷ 高さ。
    public var widthOverHeight: Double {
        switch self {
        case .portrait4x3: 3.0 / 4.0
        case .square: 1
        case .portrait16x9: 9.0 / 16.0
        }
    }

    public var next: AspectRatio {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }

    /// 縦向きの画像の中央から切り出す範囲。
    public func crop(width: Double, height: Double) -> (x: Double, y: Double, width: Double, height: Double) {
        if width / height > widthOverHeight {
            let cropped = height * widthOverHeight
            return ((width - cropped) / 2, 0, cropped, height)
        }
        let cropped = width / widthOverHeight
        return (0, (height - cropped) / 2, width, cropped)
    }
}

public enum CaptureGeometry {
    /// 縦向きで届く映像を、撮影時の持ち方に合わせて起こすための回転角(時計回り、度)。
    ///
    /// `captureAngle` は `RotationCoordinator` の撮影用の角度で、縦持ちが 90。
    /// 左右反転した自撮り映像では、回転の向きも逆になる。
    public static func uprightRotation(captureAngle: Double, mirrored: Bool) -> Int {
        let delta = Int((captureAngle - 90).rounded())
        let angle = ((mirrored ? -delta : delta) % 360 + 360) % 360
        return angle
    }

    /// 縦向きに固定した画面の文字を、持ち方に合わせて回す角度(時計回り、度)。
    ///
    /// 映像を起こす回転とは逆向きになる。近い方へ回るよう、`current` からの続きの角度で返す。
    public static func labelTilt(uprightRotation: Int, from current: Int) -> Int {
        let turn = ((-uprightRotation - current) % 360 + 360) % 360
        return current + (turn > 180 ? turn - 360 : turn)
    }

    /// プレビュー上の位置(左上が原点、0...1)を、ピントと露出の座標へ変換する。
    /// カメラ側の座標はセンサーの向き、つまり横持ちが基準。
    public static func focusPoint(x: Double, y: Double, mirrored: Bool) -> (x: Double, y: Double) {
        (x: y, y: mirrored ? x : 1 - x)
    }
}
