import AVFoundation
import CoreImage
import SelcaEngine

/// 仕上げた映像と音を 1 本の動画にする。映像と音は、それぞれ別のスレッドから届く。
///
/// 画面には、録画したコマをそのまま出す。粒子の位置まで、見たままの動画が残る。
final class VideoRecorder: @unchecked Sendable {
    enum Failure: Error {
        case empty, writing
    }

    /// マイクの音が届き始めるまで待つ長さ。過ぎたら音なしで録り始める。
    private static let soundWait = 1.0

    private let renderer = LookRenderer.shared
    private let lock = NSLock()
    // lock で守る。
    private var look = Look.original
    private var take: Take?
    private var latestSound: (format: CMFormatDescription, time: CMTime)?

    /// 録れている長さ。
    var seconds: Double { lock.withLock { take?.seconds ?? 0 } }
    var hasFailed: Bool { lock.withLock { take?.hasFailed ?? false } }

    /// 録画中に替えると、次のコマから反映する。
    func setLook(_ look: Look) {
        lock.withLock { self.look = look }
    }

    /// 画質、比率、向きは、録り始めたときのまま変えない。
    func start(aspect: AspectRatio, uprightRotation: Int, format: VideoFormat = VideoFormat(), expectsSound: Bool) {
        lock.withLock {
            take = Take(aspect: aspect, uprightRotation: uprightRotation, format: format, expectsSound: expectsSound)
        }
    }

    /// 録画中なら、録画したコマを画面に出す向きで返す。
    func append(_ frame: CIImage, at time: CMTime) -> CIImage? {
        let ready = lock.withLock { () -> (Take, Look)? in
            guard let take = self.take, prepare(take, at: time) else { return nil }
            return (take, self.look)
        }
        guard let (take, look) = ready, let buffer = take.makeBuffer() else { return nil }
        let framed = frame.cropped(to: take.aspect).resized(to: take.uprightSize)
        let finished = renderer.render(framed, with: look, grainOffset: .randomGrain())
        guard renderer.draw(finished.rotatedClockwise(degrees: take.uprightRotation), to: buffer) else { return nil }
        lock.withLock {
            // 描いている間に録画が終わっていたら、書き足さない。
            if self.take === take { take.append(buffer, at: time) }
        }
        return CIImage(cvPixelBuffer: buffer).rotatedClockwise(degrees: (360 - take.uprightRotation) % 360)
    }

    func append(sound: CMSampleBuffer) {
        guard let format = CMSampleBufferGetFormatDescription(sound) else { return }
        lock.withLock {
            latestSound = (format, sound.presentationTimeStamp)
            take?.append(sound: sound)
        }
    }

    /// 一時ファイルの場所と、最初のコマを返す。ファイルの片付けは受け取った側が行う。
    func finish() async throws -> (url: URL, firstFrame: CIImage?) {
        let finished = lock.withLock {
            defer { take = nil }
            return take
        }
        guard let finished else { throw Failure.empty }
        return (try await finished.close(), finished.firstFrame.map { CIImage(cvPixelBuffer: $0) })
    }

    /// 書き出しの用意には時間がかかるので、用意に使ったコマは録らず、次のコマから録る。
    private func prepare(_ take: Take, at time: CMTime) -> Bool {
        if take.isOpen { return !take.hasFailed }
        guard !take.hasFailed else { return false }

        let requestedAt = take.requestedAt ?? time
        take.requestedAt = requestedAt
        var soundFormat: CMFormatDescription?
        if take.expectsSound {
            if let latestSound, (time - latestSound.time).seconds < Self.soundWait {
                soundFormat = latestSound.format
            } else if (time - requestedAt).seconds < Self.soundWait {
                return false
            }
        }
        take.open(soundFormat: soundFormat)
        return false
    }
}

/// 録画 1 回分。`VideoRecorder` の lock の中で使う。
private final class Take {
    let aspect: AspectRatio
    let uprightRotation: Int
    let format: VideoFormat
    let expectsSound: Bool
    /// 縦に持ったときの大きさ。保存するときは `uprightRotation` だけ回す。
    let uprightSize: CGSize
    var requestedAt: CMTime?
    private(set) var hasFailed = false
    /// 動画に残した最初のコマ。
    private(set) var firstFrame: CVPixelBuffer?

    private let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
    private var writer: AVAssetWriter?
    private var video: AVAssetWriterInput?
    private var sound: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var startedAt: CMTime?
    private var lastTime: CMTime?

    init(aspect: AspectRatio, uprightRotation: Int, format: VideoFormat, expectsSound: Bool) {
        self.aspect = aspect
        self.uprightRotation = uprightRotation
        self.format = format
        self.expectsSound = expectsSound
        let size = format.quality.size(for: aspect)
        uprightSize = CGSize(width: size.width, height: size.height)
    }

    var isOpen: Bool { writer != nil }

    var seconds: Double {
        guard let startedAt, let lastTime else { return 0 }
        return (lastTime - startedAt).seconds
    }

    func open(soundFormat: CMFormatDescription?) {
        let isSideways = uprightRotation % 180 != 0
        let width = Int(isSideways ? uprightSize.height : uprightSize.width)
        let height = Int(isSideways ? uprightSize.width : uprightSize.height)
        do {
            let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
            let video = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings(width: width, height: height))
            video.expectsMediaDataInRealTime = true
            adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferMetalCompatibilityKey as String: true,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            ])
            guard writer.canAdd(video) else { throw VideoRecorder.Failure.writing }
            writer.add(video)
            if let soundFormat {
                let sound = AVAssetWriterInput(mediaType: .audio, outputSettings: Self.soundSettings(for: soundFormat))
                sound.expectsMediaDataInRealTime = true
                guard writer.canAdd(sound) else { throw VideoRecorder.Failure.writing }
                writer.add(sound)
                self.sound = sound
            }
            guard writer.startWriting() else { throw writer.error ?? VideoRecorder.Failure.writing }
            self.writer = writer
            self.video = video
        } catch {
            hasFailed = true
        }
    }

    func makeBuffer() -> CVPixelBuffer? {
        guard let pool = adaptor?.pixelBufferPool else { return nil }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        return buffer
    }

    func append(_ buffer: CVPixelBuffer, at time: CMTime) {
        guard let writer, let video, let adaptor else { return }
        if startedAt == nil {
            writer.startSession(atSourceTime: time)
            startedAt = time
        }
        // 書き込みが追いつかないコマは捨てる。時刻は正しいので、映像と音はずれない。
        guard video.isReadyForMoreMediaData else { return }
        if adaptor.append(buffer, withPresentationTime: time) {
            if firstFrame == nil { firstFrame = buffer }
            lastTime = time
        } else if writer.status == .failed {
            hasFailed = true
        }
    }

    func append(sound buffer: CMSampleBuffer) {
        guard let writer, let sound, let startedAt, buffer.presentationTimeStamp >= startedAt,
              sound.isReadyForMoreMediaData
        else { return }
        if !sound.append(buffer), writer.status == .failed {
            hasFailed = true
        }
    }

    func close() async throws -> URL {
        guard let writer, lastTime != nil else {
            writer?.cancelWriting()
            throw hasFailed ? VideoRecorder.Failure.writing : .empty
        }
        video?.markAsFinished()
        sound?.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: url)
            throw writer.error ?? VideoRecorder.Failure.writing
        }
        return url
    }

    /// 4K のほかは、どの端末やサービスでも再生しやすい H.264 にする。
    private func videoSettings(width: Int, height: Int) -> [String: Any] {
        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: format.bitsPerSecond(for: aspect),
            AVVideoExpectedSourceFrameRateKey: format.frameRate.rawValue,
        ]
        if !format.quality.usesHEVC {
            compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel
        }
        return [
            AVVideoCodecKey: format.quality.usesHEVC ? AVVideoCodecType.hevc : .h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: compression,
        ]
    }

    private static func soundSettings(for format: CMFormatDescription) -> [String: Any] {
        let channels = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee.mChannelsPerFrame ?? 1
        return [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: min(max(Int(channels), 1), 2),
        ]
    }
}
