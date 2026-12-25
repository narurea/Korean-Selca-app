import AVFoundation
import CoreImage
import SelcaEngine
import XCTest
@testable import Selca

/// 書き出した動画を読み戻して確かめる。
final class VideoRecorderTests: XCTestCase {
    private let recorder = VideoRecorder()

    /// 縦に持った映像の左上が、時計回り 90 度の動画では右上に来る。画面に返すコマは縦のまま。
    func testKeepsOrientationSizeAndSound() async throws {
        recorder.start(
            aspect: .portrait16x9, uprightRotation: 90, format: VideoFormat(quality: .hd), expectsSound: true
        )
        let preview = try XCTUnwrap(record(frames: 30, sound: true))
        XCTAssertEqual(preview.extent.size, CGSize(width: 720, height: 1280))
        XCTAssertGreaterThan(try color(of: preview, at: CGPoint(x: 0.05, y: 0.05)).b, 0.6)

        let video = try await finish()
        let tracks = try await video.loadTracks(withMediaType: .video)
        let size = try await tracks[0].load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 1280, height: 720))
        let seconds = try await video.load(.duration).seconds
        XCTAssertEqual(seconds, 1, accuracy: 0.4)
        let sounds = try await video.loadTracks(withMediaType: .audio)
        XCTAssertEqual(sounds.count, 1)

        // 保存の表示に使う最初のコマも、動画と同じ向き。
        let first = try XCTUnwrap(firstFrame)
        XCTAssertEqual(first.extent.size, CGSize(width: 1280, height: 720))
        XCTAssertGreaterThan(try color(of: first, at: CGPoint(x: 0.95, y: 0.05)).b, 0.6)

        let frame = try await self.frame(of: video, at: 0.5)
        XCTAssertGreaterThan(try color(of: frame, at: CGPoint(x: 0.95, y: 0.05)).b, 0.6)
        XCTAssertGreaterThan(try color(of: frame, at: CGPoint(x: 0.05, y: 0.05)).r, 0.8)
        XCTAssertGreaterThan(try color(of: frame, at: CGPoint(x: 0.95, y: 0.95)).r, 0.8)
    }

    /// カメラの映像の大きさによらず、選んだ画質の大きさで残る。4K だけ HEVC。
    func testSavesInChosenQuality() async throws {
        let expected: [(VideoQuality, CGSize, FourCharCode)] = [
            (.hd, CGSize(width: 960, height: 1280), kCMVideoCodecType_H264),
            (.fullHD, CGSize(width: 1440, height: 1920), kCMVideoCodecType_H264),
            (.uhd, CGSize(width: 2160, height: 2880), kCMVideoCodecType_HEVC),
        ]
        for (quality, size, codec) in expected {
            recorder.start(
                aspect: .portrait4x3, uprightRotation: 0, format: VideoFormat(quality: quality), expectsSound: false
            )
            record(frames: 8)
            let video = try await finish()
            let track = try await video.loadTracks(withMediaType: .video)[0]
            let (naturalSize, formats) = try await track.load(.naturalSize, .formatDescriptions)
            XCTAssertEqual(naturalSize, size)
            XCTAssertEqual(CMFormatDescriptionGetMediaSubType(formats[0]), codec)
            // 端まで絵が入っていて、色も変わらない。
            let frame = try await self.frame(of: video, at: 0.1)
            for x in [0.01, 0.99] {
                let edge = try color(of: frame, at: CGPoint(x: x, y: 0.98))
                XCTAssertEqual(edge.r, 0.87, accuracy: 0.03, "\(quality)")
                XCTAssertEqual(edge.b, 0.58, accuracy: 0.03, "\(quality)")
            }
        }
    }

    func testKeepsSixtyFramesPerSecond() async throws {
        recorder.start(
            aspect: .square, uprightRotation: 0, format: VideoFormat(quality: .hd, frameRate: .fps60), expectsSound: false
        )
        record(frames: 60, framesPerSecond: 60)
        let rate = try await finish().loadTracks(withMediaType: .video)[0].load(.nominalFrameRate)
        XCTAssertEqual(rate, 60, accuracy: 3)
    }

    /// 動画の色が、写真で保存したときの色と揃うこと。
    func testColorMatchesPhoto() async throws {
        for id in ["ichigo", "seoul", "mono"] {
            let look = Look(filterID: id)
            recorder.setLook(look)
            recorder.start(aspect: .square, uprightRotation: 0, expectsSound: false)
            record(frames: 8)
            let actual = try color(of: await frame(of: finish(), at: 0.1), at: CGPoint(x: 0.5, y: 0.5))
            let expected = try color(of: LookRenderer.shared.render(scene, with: look), at: CGPoint(x: 0.5, y: 0.5))
            XCTAssertEqual(actual.r, expected.r, accuracy: 0.03, "\(id) r")
            XCTAssertEqual(actual.g, expected.g, accuracy: 0.03, "\(id) g")
            XCTAssertEqual(actual.b, expected.b, accuracy: 0.03, "\(id) b")
        }
    }

    func testLookCanChangeWhileRecording() async throws {
        recorder.start(aspect: .square, uprightRotation: 0, expectsSound: false)
        record(frames: 15)
        recorder.setLook(Look(filterID: "mono"))
        record(frames: 15)
        let video = try await finish()
        let before = try color(of: await frame(of: video, at: 0.1), at: CGPoint(x: 0.5, y: 0.5))
        let after = try color(of: await frame(of: video, at: 0.9), at: CGPoint(x: 0.5, y: 0.5))
        XCTAssertGreaterThan(before.r - before.b, 0.15)
        XCTAssertEqual(after.r, after.b, accuracy: 0.03)
    }

    /// マイクが使えないままでも、少し待ってから音なしで録る。
    func testRecordsWithoutSoundWhenMicrophoneStaysSilent() async throws {
        recorder.start(aspect: .square, uprightRotation: 0, expectsSound: true)
        record(frames: 20)
        XCTAssertEqual(recorder.seconds, 0)
        record(frames: 25)
        let sounds = try await finish().loadTracks(withMediaType: .audio)
        XCTAssertEqual(sounds.count, 0)
    }

    func testStereoSound() async throws {
        recorder.start(aspect: .square, uprightRotation: 0, expectsSound: true)
        record(frames: 15, sound: true, channels: 2)
        let sounds = try await finish().loadTracks(withMediaType: .audio)
        XCTAssertEqual(sounds.count, 1)
    }

    func testStoppingBeforeFirstFrameIsEmpty() async {
        recorder.start(aspect: .square, uprightRotation: 0, expectsSound: false)
        do {
            _ = try await recorder.finish()
            XCTFail("空の録画が成功した")
        } catch {
            XCTAssertEqual(error as? VideoRecorder.Failure, .empty)
        }
        XCTAssertNil(recorder.append(scene, at: CMTime(value: 0, timescale: 30)))
    }

    // MARK: - 映像の用意と計測

    /// 肌色の画面の左上に、青い目印を置いたもの。
    private let scene: CIImage = {
        let size = CGRect(x: 0, y: 0, width: 360, height: 480)
        let skin = CIImage(color: CIColor(red: 0.87, green: 0.68, blue: 0.58)).cropped(to: size)
        let mark = CIImage(color: CIColor(red: 0.1, green: 0.2, blue: 0.9))
            .cropped(to: CGRect(x: 0, y: 400, width: 120, height: 80))
        return mark.composited(over: skin)
    }()

    private var clock = CMTime(value: 0, timescale: 30)

    /// 本物のカメラと同じ間隔で流す。
    @discardableResult
    private func record(frames: Int, sound: Bool = false, channels: Int = 1, framesPerSecond: Int32 = 30) -> CIImage? {
        var last: CIImage?
        for _ in 0..<frames {
            if sound, let tone = SimulatedCamera.tone(from: clock, seconds: 1.0 / 30, channels: channels) {
                recorder.append(sound: tone)
            }
            last = recorder.append(scene, at: clock) ?? last
            clock = clock + CMTime(value: 1, timescale: framesPerSecond)
            Thread.sleep(forTimeInterval: 1.0 / 30)
        }
        return last
    }

    private var firstFrame: CIImage?

    private func finish() async throws -> AVURLAsset {
        let url: URL
        (url, firstFrame) = try await recorder.finish()
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return AVURLAsset(url: url)
    }

    private func frame(of video: AVAsset, at seconds: Double) async throws -> CIImage {
        let generator = AVAssetImageGenerator(asset: video)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 10)
        return CIImage(cgImage: try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image)
    }

    /// 左上を原点にした割合の位置の、まわり 8 画素の平均。
    private func color(of image: CIImage, at point: CGPoint) throws -> RGB {
        let extent = image.extent
        let center = CGPoint(x: extent.minX + extent.width * point.x, y: extent.maxY - extent.height * point.y)
        let bounds = CGRect(x: center.x.rounded() - 4, y: center.y.rounded() - 4, width: 8, height: 8)
        var bytes = [UInt8](repeating: 0, count: 256)
        LookRenderer.shared.context.render(
            image, toBitmap: &bytes, rowBytes: 32, bounds: bounds,
            format: .RGBA8, colorSpace: LookRenderer.shared.colorSpace
        )
        let sum = { (channel: Int) in
            Float(stride(from: channel, to: 256, by: 4).reduce(0) { $0 + Int(bytes[$1]) }) / (64 * 255)
        }
        return RGB(sum(0), sum(1), sum(2))
    }
}
