import AVFoundation
import CoreImage
import SelcaEngine

/// 実機のカメラ。セッションの操作はすべて `sessionQueue` 上で行う。
final class CameraService: NSObject, CameraFeed, @unchecked Sendable {
    private static let maxZoom: CGFloat = 5
    /// 編集や保存を軽く保つため、写真は約 1200 万画素までにする。
    private static let maxPhotoPixels = 4032 * 3024

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "selca.camera.session", qos: .userInitiated)
    private let frameQueue = DispatchQueue(label: "selca.camera.frames", qos: .userInteractive)
    private let soundQueue = DispatchQueue(label: "selca.camera.sound", qos: .userInitiated)
    private let videoOutput = AVCaptureVideoDataOutput()
    private let photoOutput = AVCapturePhotoOutput()
    private let soundOutput = AVCaptureAudioDataOutput()

    // sessionQueue でのみ触る。
    private var request = CaptureRequest.photo(silent: true, quality: .standard)
    private var input: AVCaptureDeviceInput?
    private var microphoneInput: AVCaptureDeviceInput?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private var pendingPhoto: CheckedContinuation<CIImage, Error>?

    // lock で守る。
    private let lock = NSLock()
    private var handlers = CameraHandlers()
    private var latestFrame: CIImage?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(sessionFailed),
            name: AVCaptureSession.runtimeErrorNotification, object: session
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(sessionInterrupted),
            name: AVCaptureSession.wasInterruptedNotification, object: session
        )
    }

    func setHandlers(_ handlers: CameraHandlers) {
        lock.withLock { self.handlers = handlers }
    }

    private var currentHandlers: CameraHandlers { lock.withLock { handlers } }

    func requestAccess() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .video)
    }

    func requestMicrophoneAccess() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    func support(for position: CameraPosition) async -> CameraSupport {
        guard let device = Self.device(for: position) else { return CameraSupport() }
        return CameraSupport(formats: Self.formats(of: device).map { $0.info })
    }

    func start(position: CameraPosition, request: CaptureRequest) async throws {
        try await onSessionQueue { [self] in
            if input?.device.position == Self.devicePosition(position) {
                try apply(request)
            } else {
                // 新しいカメラ向けの設定なので、いまのカメラには当てない。
                self.request = request
                try configure(position: position)
            }
            if !session.isRunning {
                // 離れている間に古くなったコマを、再開直後の写真に使わない。
                lock.withLock { latestFrame = nil }
                session.startRunning()
            }
        }
    }

    func stop() {
        sessionQueue.async { [self] in
            if session.isRunning {
                session.stopRunning()
            }
        }
    }

    // MARK: - 撮影

    func capture(silent: Bool, flash: Bool) async throws -> CameraShot {
        let image = silent ? try await captureFrame(torch: flash) : try await capturePhoto(flash: flash)
        let rotation = try await onSessionQueue { [self] in
            rotationCoordinator.map { Self.uprightRotation($0, mirrored: input?.device.position == .front) } ?? 0
        }
        return CameraShot(image: image, uprightRotation: rotation)
    }

    private func captureFrame(torch: Bool) async throws -> CIImage {
        if torch {
            try await setTorch(.on)
            // ライトの点灯後、露出が落ち着くまで待つ。
            try? await Task.sleep(for: .milliseconds(450))
        }
        let frame = await nextFrame()
        if torch {
            try? await setTorch(.off)
        }
        guard let frame else { throw CameraError.captureFailed }
        return frame
    }

    /// 起動や切り替えの直後は映像がまだ届いていないので、最大 1 秒だけ待つ。
    private func nextFrame() async -> CIImage? {
        for _ in 0..<20 {
            if let frame = lock.withLock({ latestFrame }) { return frame }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }

    private func setTorch(_ mode: AVCaptureDevice.TorchMode) async throws {
        try await onSessionQueue { [self] in
            guard let device = input?.device, device.hasTorch, device.isTorchModeSupported(mode) else { return }
            try device.lockForConfiguration()
            device.torchMode = mode
            device.unlockForConfiguration()
        }
    }

    private func capturePhoto(flash: Bool) async throws -> CIImage {
        try await withCheckedThrowingContinuation { continuation in
            sessionQueue.async { [self] in
                guard session.isRunning, pendingPhoto == nil else {
                    continuation.resume(throwing: CameraError.captureFailed)
                    return
                }
                pendingPhoto = continuation
                let settings = AVCapturePhotoSettings()
                settings.maxPhotoDimensions = photoOutput.maxPhotoDimensions
                settings.flashMode = flash && photoOutput.supportedFlashModes.contains(.on) ? .on : .off
                photoOutput.capturePhoto(with: settings, delegate: self)
            }
        }
    }

    func setRequest(_ request: CaptureRequest) {
        sessionQueue.async { [self] in try? apply(request) }
    }

    /// カメラがまだ決まっていなければ覚えておくだけにして、`configure` のときに使う。
    private func apply(_ request: CaptureRequest) throws {
        guard request != self.request else { return }
        self.request = request
        guard let device = input?.device else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        try selectFormat(for: device)
    }

    // MARK: - 動画

    func setMicrophone(_ isOn: Bool) {
        sessionQueue.async { [self] in
            guard isOn != (microphoneInput != nil) else { return }
            if isOn { addMicrophone() } else { removeMicrophone() }
        }
    }

    func waitForSetup() async {
        try? await onSessionQueue {}
        await withCheckedContinuation { continuation in
            frameQueue.async { continuation.resume() }
        }
    }

    private func addMicrophone() {
        guard let device = AVCaptureDevice.default(for: .audio),
              let microphone = try? AVCaptureDeviceInput(device: device)
        else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(microphone) else { return }
        session.addInput(microphone)
        microphoneInput = microphone
        soundOutput.setSampleBufferDelegate(self, queue: soundQueue)
        if session.canAddOutput(soundOutput) {
            session.addOutput(soundOutput)
        }
    }

    private func removeMicrophone() {
        session.beginConfiguration()
        session.removeOutput(soundOutput)
        microphoneInput.map(session.removeInput)
        microphoneInput = nil
        session.commitConfiguration()
        // マイクのために止めた、ほかのアプリの音楽を再開させる。
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func setLight(_ isOn: Bool) {
        Task { try? await setTorch(isOn ? .on : .off) }
    }

    // MARK: - 操作

    func setZoom(_ factor: CGFloat) async -> CGFloat {
        let applied = try? await onSessionQueue { [self] in
            guard let device = input?.device else { return CGFloat(1) }
            let limit = min(device.maxAvailableVideoZoomFactor, Self.maxZoom)
            let clamped = min(max(factor, 1), limit)
            try device.lockForConfiguration()
            device.videoZoomFactor = clamped
            device.unlockForConfiguration()
            return clamped
        }
        return applied ?? 1
    }

    func focus(at point: CGPoint) {
        sessionQueue.async { [self] in
            guard let device = input?.device, (try? device.lockForConfiguration()) != nil else { return }
            defer { device.unlockForConfiguration() }
            let converted = CaptureGeometry.focusPoint(x: point.x, y: point.y, mirrored: device.position == .front)
            let target = CGPoint(x: converted.x, y: converted.y)
            if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusPointOfInterest = target
                device.focusMode = .continuousAutoFocus
            }
            if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposurePointOfInterest = target
                device.exposureMode = .continuousAutoExposure
            }
        }
    }

    // MARK: - 準備

    private func configure(position: CameraPosition) throws {
        guard let device = Self.device(for: position) else { throw CameraError.unavailable }
        let newInput = try AVCaptureDeviceInput(device: device)

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        let previousInput = input
        if let previousInput {
            session.removeInput(previousInput)
        }
        guard session.canAddInput(newInput) else {
            if let previousInput, session.canAddInput(previousInput) {
                session.addInput(previousInput)
            }
            throw CameraError.unavailable
        }
        session.addInput(newInput)
        input = newInput

        if !session.outputs.contains(videoOutput) {
            try addOutputs()
        }
        try selectFormat(for: device)
        alignConnections(mirrored: position == .front)
        observeRotation(of: device)
        // 切り替え直後に、前のカメラの映像が写真として保存されるのを防ぐ。
        lock.withLock { latestFrame = nil }
    }

    private static func devicePosition(_ position: CameraPosition) -> AVCaptureDevice.Position {
        position == .front ? .front : .back
    }

    private static func device(for position: CameraPosition) -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: devicePosition(position))
    }

    private func addOutputs() throws {
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: frameQueue)
        guard session.canAddOutput(videoOutput) else { throw CameraError.unavailable }
        session.addOutput(videoOutput)
        guard session.canAddOutput(photoOutput) else { throw CameraError.unavailable }
        session.addOutput(photoOutput)
    }

    /// 頼まれた画質とコマ数に合う形式へ替える。倍率は保つ。
    private func selectFormat(for device: AVCaptureDevice) throws {
        let formats = Self.formats(of: device)
        guard let index = CameraSupport(formats: formats.map { $0.info }).bestIndex(for: request) else {
            session.sessionPreset = .photo
            return
        }
        let format = formats[index].format
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        // 形式を一度も指定していないと、いま同じ形式でも、セッションが後から別の形式に替えてしまう。
        if device.activeFormat != format || session.sessionPreset != .inputPriority {
            let zoom = device.videoZoomFactor
            device.activeFormat = format
            device.videoZoomFactor = min(zoom, device.maxAvailableVideoZoomFactor)
            // 前の大きさのコマを、切り替え直後の写真に使わない。
            lock.withLock { latestFrame = nil }
        }
        let duration = CMTime(value: 1, timescale: CMTimeScale(request.frameRate.rawValue))
        // 前の設定と上下が逆転しないよう、いったん標準に戻してから決める。
        device.activeVideoMinFrameDuration = .invalid
        device.activeVideoMaxFrameDuration = .invalid
        device.activeVideoMinFrameDuration = duration
        if request.holdsFrameRate {
            device.activeVideoMaxFrameDuration = duration
        }
        if let size = Self.photoDimensions(format) {
            photoOutput.maxPhotoDimensions = size
        }
    }

    private static func formats(of device: AVCaptureDevice) -> [(format: AVCaptureDevice.Format, info: CameraFormat)] {
        device.formats.compactMap { format in
            let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            let subtype = CMFormatDescriptionGetMediaSubType(format.formatDescription)
            guard size.width * 3 == size.height * 4, subtype == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange else {
                return nil
            }
            return (format, CameraFormat(
                width: Int(size.width), height: Int(size.height),
                frameRates: format.videoSupportedFrameRateRanges.map { $0.minFrameRate...$0.maxFrameRate },
                photoPixels: photoPixels(format)
            ))
        }
    }

    private static func photoDimensions(_ format: AVCaptureDevice.Format) -> CMVideoDimensions? {
        let sizes = format.supportedMaxPhotoDimensions
        let fitting = sizes.filter { Int($0.width) * Int($0.height) <= maxPhotoPixels }
        return fitting.max { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) } ?? sizes.first
    }

    private static func photoPixels(_ format: AVCaptureDevice.Format) -> Int {
        photoDimensions(format).map { Int($0.width) * Int($0.height) } ?? 0
    }

    /// 映像と写真を、どちらも縦向き、自撮りは左右反転で受け取る。
    private func alignConnections(mirrored: Bool) {
        for connection in [videoOutput.connection(with: .video), photoOutput.connection(with: .video)] {
            guard let connection else { continue }
            if connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = mirrored
            }
        }
    }

    private func observeRotation(of device: AVCaptureDevice) {
        let mirrored = device.position == .front
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        rotationCoordinator = coordinator
        rotationObservation = coordinator.observe(
            \.videoRotationAngleForHorizonLevelCapture, options: .initial
        ) { [weak self] coordinator, _ in
            guard let self else { return }
            self.currentHandlers.rotation(Self.uprightRotation(coordinator, mirrored: mirrored))
        }
    }

    private static func uprightRotation(_ coordinator: AVCaptureDevice.RotationCoordinator, mirrored: Bool) -> Int {
        CaptureGeometry.uprightRotation(
            captureAngle: Double(coordinator.videoRotationAngleForHorizonLevelCapture), mirrored: mirrored
        )
    }

    @objc private func sessionInterrupted(_ notification: Notification) {
        currentHandlers.interruption()
    }

    @objc private func sessionFailed(_ notification: Notification) {
        currentHandlers.interruption()
        sessionQueue.async { [self] in
            if !session.isRunning {
                session.startRunning()
            }
        }
    }

    private func onSessionQueue<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            sessionQueue.async {
                continuation.resume(with: Result(catching: work))
            }
        }
    }
}

extension CameraService: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === soundOutput {
            currentHandlers.sound(sampleBuffer)
            return
        }
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let frame = CIImage(cvPixelBuffer: buffer)
        lock.withLock { latestFrame = frame }
        currentHandlers.frame(frame, sampleBuffer.presentationTimeStamp)
    }
}

extension CameraService: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let image = photo.fileDataRepresentation().flatMap {
            CIImage(data: $0, options: [.applyOrientationProperty: true])
        }
        if let image {
            finishPhoto(.success(image))
        } else {
            finishPhoto(.failure(error ?? CameraError.captureFailed))
        }
    }

    /// 写真が届かないまま撮影が中断された場合も、待っている側へ必ず結果を返す。
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor settings: AVCaptureResolvedPhotoSettings, error: Error?) {
        finishPhoto(.failure(error ?? CameraError.captureFailed))
    }

    private func finishPhoto(_ result: Result<CIImage, Error>) {
        sessionQueue.async { [self] in
            pendingPhoto?.resume(with: result)
            pendingPhoto = nil
        }
    }
}
