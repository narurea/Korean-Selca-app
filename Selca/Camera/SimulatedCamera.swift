#if targetEnvironment(simulator)
import CoreImage
import CoreMedia
import SelcaEngine
import UIKit

/// シミュレータにはカメラがないので、描いた部屋の絵を映像の代わりに、440Hz の音をマイクの代わりに流す。持ち方はシミュレータの向きに従う。
final class SimulatedCamera: CameraFeed, @unchecked Sendable {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "selca.camera.simulated")
    private var handlers = CameraHandlers()
    /// マイクが入っている間、次に流す音の時刻。
    private var soundTime: CMTime?
    private var uprightRotation = 0
    private var timer: DispatchSourceTimer?
    private var scene: CIImage?
    private var zoom: CGFloat = 1
    private var position = CameraPosition.front

    /// 前後のカメラで選べるものが違う機種をまねる。
    private static func support(for position: CameraPosition) -> CameraSupport {
        CameraSupport(formats: [
            CameraFormat(width: 1920, height: 1440, frameRates: [1...60], photoPixels: 12_000_000),
            CameraFormat(width: 4032, height: 3024, frameRates: [position == .front ? 1...30 : 1...60], photoPixels: 12_000_000),
        ])
    }

    func setHandlers(_ handlers: CameraHandlers) {
        lock.withLock { self.handlers = handlers }
        Task { @MainActor in
            UIDevice.current.beginGeneratingDeviceOrientationNotifications()
            NotificationCenter.default.addObserver(
                self, selector: #selector(orientationChanged),
                name: UIDevice.orientationDidChangeNotification, object: nil
            )
        }
    }

    @MainActor @objc private func orientationChanged() {
        let rotation: Int
        switch UIDevice.current.orientation {
        case .portrait: rotation = 0
        case .landscapeRight: rotation = 90
        case .portraitUpsideDown: rotation = 180
        case .landscapeLeft: rotation = 270
        default: return
        }
        let handlers = lock.withLock {
            uprightRotation = rotation
            return self.handlers
        }
        handlers.rotation(rotation)
    }

    func requestAccess() async -> Bool { true }
    func requestMicrophoneAccess() async -> Bool { true }

    func setMicrophone(_ isOn: Bool) {
        lock.withLock {
            if !isOn { soundTime = nil } else if soundTime == nil { soundTime = Self.now }
        }
    }

    func waitForSetup() async {}
    func setLight(_ isOn: Bool) {}

    func support(for position: CameraPosition) async -> CameraSupport { Self.support(for: position) }

    func setRequest(_ request: CaptureRequest) {
        let position = lock.withLock { self.position }
        let scene = Self.drawScene(position: position, request: request)
        lock.withLock { self.scene = scene }
    }

    func start(position: CameraPosition, request: CaptureRequest) async throws {
        lock.withLock { self.position = position }
        setRequest(request)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(100))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let now = Self.now
            let (handlers, frame, soundTime) = lock.withLock {
                defer { if self.soundTime != nil { self.soundTime = now } }
                return (self.handlers, self.currentFrame(), self.soundTime)
            }
            if let frame { handlers.frame(frame, now) }
            if let soundTime, let tone = Self.tone(from: soundTime, seconds: (now - soundTime).seconds) {
                handlers.sound(tone)
            }
        }
        lock.withLock {
            self.timer?.cancel()
            self.timer = timer
        }
        timer.resume()
    }

    func stop() {
        lock.withLock {
            timer?.cancel()
            timer = nil
        }
    }

    func capture(silent: Bool, flash: Bool) async throws -> CameraShot {
        let (frame, rotation) = lock.withLock { (currentFrame(), uprightRotation) }
        guard let frame else { throw CameraError.captureFailed }
        return CameraShot(image: frame, uprightRotation: rotation)
    }

    func setZoom(_ factor: CGFloat) async -> CGFloat {
        lock.withLock {
            zoom = min(max(factor, 1), 5)
            return zoom
        }
    }

    func focus(at point: CGPoint) {}

    private func currentFrame() -> CIImage? {
        guard let scene, zoom > 1 else { return scene }
        let size = CGSize(width: scene.extent.width / zoom, height: scene.extent.height / zoom)
        let rect = CGRect(
            x: (scene.extent.width - size.width) / 2, y: (scene.extent.height - size.height) / 2,
            width: size.width, height: size.height
        )
        return scene.cropped(to: rect)
            .transformed(by: CGAffineTransform(scaleX: zoom, y: zoom))
            .movedToOrigin
    }

    private static var now: CMTime { CMClockGetTime(CMClockGetHostTimeClock()) }

    static func tone(from start: CMTime, seconds: Double, channels: Int = 1) -> CMSampleBuffer? {
        let rate = 44_100.0
        let count = Int(seconds * rate)
        guard count > 0 else { return nil }
        let samples = (0..<count).flatMap { i in
            [Int16](repeating: Int16(sin(Double(i) / rate * 440 * 2 * .pi) * 3000), count: channels)
        }
        let bytesPerFrame = UInt32(channels * MemoryLayout<Int16>.size)
        var description = AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: bytesPerFrame, mFramesPerPacket: 1, mBytesPerFrame: bytesPerFrame,
            mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 16, mReserved: 0
        )
        let length = samples.count * MemoryLayout<Int16>.size
        var format: CMAudioFormatDescription?
        var block: CMBlockBuffer?
        CMAudioFormatDescriptionCreate(
            allocator: nil, asbd: &description, layoutSize: 0, layout: nil,
            magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format
        )
        CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: length, blockAllocator: nil, customBlockSource: nil,
            offsetToData: 0, dataLength: length, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block
        )
        guard let format, let block else { return nil }
        CMBlockBufferReplaceDataBytes(with: samples, blockBuffer: block, offsetIntoDestination: 0, dataLength: length)
        var buffer: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: count,
            presentationTimeStamp: start, packetDescriptions: nil, sampleBufferOut: &buffer
        )
        return buffer
    }

    private static func drawScene(position: CameraPosition, request: CaptureRequest) -> CIImage? {
        let size = CGSize(width: 1440, height: 1920)
        let format = UIGraphicsImageRendererFormat()
        format.scale = support(for: position).bestIndex(for: request) == 1 ? 2.1 : 1
        format.opaque = true
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            func fill(_ color: UIColor, _ path: UIBezierPath) {
                color.setFill()
                path.fill()
            }
            func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor {
                UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: 1)
            }

            let wall = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                colors: [rgb(236, 224, 205).cgColor, rgb(176, 160, 142).cgColor] as CFArray, locations: nil
            )!
            cg.drawLinearGradient(wall, start: .zero, end: CGPoint(x: 1440, y: 1500), options: .drawsAfterEndLocation)

            // 窓と空
            fill(.white, UIBezierPath(roundedRect: CGRect(x: 120, y: 160, width: 480, height: 640), cornerRadius: 16))
            fill(rgb(122, 176, 222), UIBezierPath(rect: CGRect(x: 150, y: 190, width: 200, height: 580)))
            fill(rgb(122, 176, 222), UIBezierPath(rect: CGRect(x: 370, y: 190, width: 200, height: 580)))
            fill(rgb(245, 248, 250), UIBezierPath(ovalIn: CGRect(x: 170, y: 420, width: 160, height: 80)))
            fill(rgb(245, 248, 250), UIBezierPath(ovalIn: CGRect(x: 400, y: 300, width: 150, height: 70)))

            // 棚と植物
            fill(rgb(128, 88, 58), UIBezierPath(rect: CGRect(x: 960, y: 760, width: 480, height: 36)))
            fill(rgb(196, 98, 70), UIBezierPath(roundedRect: CGRect(x: 1120, y: 620, width: 150, height: 140), cornerRadius: 18))
            for (dx, dy) in [(-90, -150), (0, -210), (90, -150), (-40, -90), (50, -100)] {
                fill(rgb(74, 120, 66), UIBezierPath(ovalIn: CGRect(x: 1150 + dx, y: 560 + dy, width: 90, height: 170)))
            }

            if position == .front {
                // 自撮りの構図。肌、髪、唇の色を確かめるための簡単な人物。
                fill(rgb(52, 38, 34), UIBezierPath(roundedRect: CGRect(x: 420, y: 620, width: 600, height: 1000), cornerRadius: 290))
                fill(rgb(240, 238, 234), UIBezierPath(roundedRect: CGRect(x: 230, y: 1470, width: 980, height: 620), cornerRadius: 240))
                fill(rgb(214, 164, 138), UIBezierPath(roundedRect: CGRect(x: 630, y: 1240, width: 180, height: 300), cornerRadius: 80))
                fill(rgb(230, 184, 158), UIBezierPath(ovalIn: CGRect(x: 510, y: 760, width: 420, height: 570)))
                fill(rgb(52, 38, 34), UIBezierPath(ovalIn: CGRect(x: 480, y: 670, width: 480, height: 230)))
                fill(rgb(226, 150, 138).withAlphaComponent(0.55), UIBezierPath(ovalIn: CGRect(x: 545, y: 1070, width: 110, height: 66)))
                fill(rgb(226, 150, 138).withAlphaComponent(0.55), UIBezierPath(ovalIn: CGRect(x: 785, y: 1070, width: 110, height: 66)))
                fill(rgb(48, 34, 32), UIBezierPath(ovalIn: CGRect(x: 592, y: 990, width: 58, height: 46)))
                fill(rgb(48, 34, 32), UIBezierPath(ovalIn: CGRect(x: 790, y: 990, width: 58, height: 46)))
                fill(rgb(196, 84, 88), UIBezierPath(roundedRect: CGRect(x: 666, y: 1200, width: 108, height: 38), cornerRadius: 19))
            } else {
                // 机とデザート。
                fill(rgb(158, 116, 80), UIBezierPath(rect: CGRect(x: 0, y: 1280, width: 1440, height: 640)))
                fill(rgb(246, 244, 240), UIBezierPath(ovalIn: CGRect(x: 320, y: 1360, width: 800, height: 380)))
                fill(rgb(236, 190, 96), UIBezierPath(roundedRect: CGRect(x: 540, y: 1270, width: 360, height: 290), cornerRadius: 60))
                fill(rgb(122, 58, 26), UIBezierPath(ovalIn: CGRect(x: 540, y: 1230, width: 360, height: 120)))
                fill(rgb(204, 36, 48), UIBezierPath(ovalIn: CGRect(x: 670, y: 1160, width: 100, height: 100)))
            }
        }
        return image.cgImage.map { CIImage(cgImage: $0) }
    }
}
#endif
