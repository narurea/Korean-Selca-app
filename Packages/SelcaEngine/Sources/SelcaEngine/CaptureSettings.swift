import Foundation

/// 動画の画質。
public enum VideoQuality: String, CaseIterable, Codable, Sendable {
    case hd
    case fullHD
    case uhd

    public var label: String {
        switch self {
        case .hd: "HD"
        case .fullHD: "フルHD"
        case .uhd: "4K"
        }
    }

    /// 縦に持ったときの動画の大きさ。9:16 で、それぞれの名前どおりの画素数になる。
    public func size(for aspect: AspectRatio) -> (width: Int, height: Int) {
        let (maxWidth, maxHeight) = switch self {
        case .hd: (960.0, 1280.0)
        case .fullHD: (1440.0, 1920.0)
        case .uhd: (2160.0, 3840.0)
        }
        let width = min(maxWidth, maxHeight * aspect.widthOverHeight)
        return (Int(width), Int((width / aspect.widthOverHeight).rounded()))
    }

    /// H.264 では 4K の大きさを扱いきれないので、4K だけ HEVC にする。
    public var usesHEVC: Bool { self == .uhd }
}

public enum FrameRate: Int, CaseIterable, Codable, Sendable {
    case fps24 = 24
    case fps30 = 30
    case fps60 = 60
}

/// 動画の画質と、1 秒あたりのコマ数の組み合わせ。
public struct VideoFormat: Equatable, Codable, Sendable {
    public var quality: VideoQuality
    public var frameRate: FrameRate

    public init(quality: VideoQuality = .fullHD, frameRate: FrameRate = .fps30) {
        self.quality = quality
        self.frameRate = frameRate
    }

    public func bitsPerSecond(for aspect: AspectRatio) -> Int {
        let size = quality.size(for: aspect)
        let bitsPerPixel = quality.usesHEVC ? 4.0 : 6.0
        // コマ数が倍になっても、前のコマとの差が小さくなるので、容量は倍にはならない。
        let motion = switch frameRate {
        case .fps24: 0.85
        case .fps30: 1.0
        case .fps60: 1.5
        }
        return Int(Double(size.width * size.height) * bitsPerPixel * motion)
    }

    /// 音声(約 128kbps)を含めた、1 分あたりの容量の目安。
    public func megabytesPerMinute(for aspect: AspectRatio) -> Int {
        Int((Double(bitsPerSecond(for: aspect) + 128_000) * 60 / 8 / 1_000_000).rounded())
    }
}

/// 静音で撮る写真の画質。映像の 1 コマを使うので、映像の大きさで決まる。
public enum SilentPhotoQuality: String, CaseIterable, Codable, Sendable {
    case standard
    case high

    public var label: String {
        switch self {
        case .standard: "標準"
        case .high: "高画質"
        }
    }
}

/// カメラに頼む映像。
public struct CaptureRequest: Equatable, Sendable {
    /// センサーの向き、つまり横持ちでの幅の上限。
    public let maxWidth: Int
    public let frameRate: FrameRate
    /// 暗い場所でもコマ数を落とさない。写真では、落として明るく撮る方を優先する。
    public let holdsFrameRate: Bool

    static let standardWidth = 2048
    static let highWidth = 4100

    public static func video(_ format: VideoFormat) -> CaptureRequest {
        CaptureRequest(
            maxWidth: format.quality == .uhd ? highWidth : standardWidth,
            frameRate: format.frameRate, holdsFrameRate: true
        )
    }

    /// 静音でなければ写真は別に撮るので、映像は軽いままにする。
    public static func photo(silent: Bool, quality: SilentPhotoQuality) -> CaptureRequest {
        CaptureRequest(
            maxWidth: silent && quality == .high ? highWidth : standardWidth, frameRate: .fps30, holdsFrameRate: false
        )
    }
}

/// カメラが出せる 4:3 の映像の形式。大きさは横持ちが基準。
public struct CameraFormat: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let frameRates: [ClosedRange<Double>]
    /// 静音でない写真の画素数。
    public let photoPixels: Int

    public init(width: Int, height: Int, frameRates: [ClosedRange<Double>], photoPixels: Int) {
        self.width = width
        self.height = height
        self.frameRates = frameRates
        self.photoPixels = photoPixels
    }

    func supports(_ rate: FrameRate) -> Bool {
        frameRates.contains { $0.contains(Double(rate.rawValue)) }
    }
}

/// いまのカメラで選べるもの。機種と、前後のどちらのカメラかで変わる。
public struct CameraSupport: Equatable, Sendable {
    private static let uhdWidth = 3840
    private let formats: [CameraFormat]

    public init(formats: [CameraFormat] = []) {
        self.formats = formats
    }

    /// 頼まれた映像にいちばん合う形式の番号。上限の中で最も大きく、同じ大きさなら写真の画素数が多いもの。
    public func bestIndex(for request: CaptureRequest) -> Int? {
        formats.indices
            .filter { (1280...request.maxWidth).contains(formats[$0].width) && formats[$0].supports(request.frameRate) }
            .max { (formats[$0].width, formats[$0].photoPixels) < (formats[$1].width, formats[$1].photoPixels) }
    }

    public func supports(_ format: VideoFormat) -> Bool {
        guard let index = bestIndex(for: .video(format)) else { return format == VideoFormat() }
        return format.quality != .uhd || formats[index].width >= Self.uhdWidth
    }

    public func supports(_ quality: VideoQuality) -> Bool {
        FrameRate.allCases.contains { supports(VideoFormat(quality: quality, frameRate: $0)) }
    }

    /// 選んだ設定をこのカメラで使えないときは、画質を保ってコマ数を下げ、それでもだめなら画質を下げる。
    public func resolve(_ format: VideoFormat) -> VideoFormat {
        for quality in VideoQuality.allCases.reversed() where quality.rank <= format.quality.rank {
            for rate in FrameRate.allCases.reversed() where rate.rawValue <= format.frameRate.rawValue {
                let candidate = VideoFormat(quality: quality, frameRate: rate)
                if supports(candidate) { return candidate }
            }
        }
        return VideoFormat()
    }

    public var hasHighSilentPhoto: Bool {
        guard let high = silentPhotoFormat(.high), let standard = silentPhotoFormat(.standard) else { return false }
        return high.width > standard.width
    }

    /// 静音で撮る写真の、縦に持ったときの大きさ。
    public func silentPhotoSize(_ quality: SilentPhotoQuality, aspect: AspectRatio) -> (width: Int, height: Int)? {
        silentPhotoFormat(quality).map {
            let crop = aspect.crop(width: Double($0.height), height: Double($0.width))
            return (Int(crop.width), Int(crop.height))
        }
    }

    private func silentPhotoFormat(_ quality: SilentPhotoQuality) -> CameraFormat? {
        bestIndex(for: .photo(silent: true, quality: quality)).map { formats[$0] }
    }
}

private extension VideoQuality {
    var rank: Int { Self.allCases.firstIndex(of: self)! }
}
