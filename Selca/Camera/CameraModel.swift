import AVFoundation
import CoreImage
import Observation
import SelcaEngine
import UIKit

@MainActor
@Observable
final class CameraModel {
    enum Permission {
        case unknown, granted, denied
    }

    enum Mode {
        case photo, video
    }

    enum Recording {
        case idle, preparing, running, saving
    }

    enum Failure: Identifiable {
        case camera, capture, tooShort, saveDenied, save, microphoneDenied
        var id: Self { self }
    }

    struct SavedItem {
        let id = UUID()
        /// 作れなくても、保存できたことは伝える。
        let image: UIImage?
        var probe = ""
        let isVideo: Bool
    }

    var look: Look {
        didSet {
            guard look != oldValue else { return }
            recorder.setLook(look)
            save()
        }
    }
    var silent: Bool {
        didSet {
            guard silent != oldValue else { return }
            save()
            feed.setRequest(request)
        }
    }
    var silentPhotoQuality: SilentPhotoQuality {
        didSet {
            guard silentPhotoQuality != oldValue else { return }
            save()
            feed.setRequest(request)
        }
    }
    /// 選んだ動画の設定。いまのカメラで使えないものは `videoFormat` で置き換える。
    private var preferredVideo: VideoFormat
    /// いまのカメラで選べる画質とコマ数。
    private(set) var support = CameraSupport()
    private(set) var microphone: Bool
    private(set) var aspect: AspectRatio
    private(set) var position: CameraPosition
    /// 動画では、録画中に背面のライトを点ける。
    var flash = false {
        didSet { if isRecording { updateLight() } }
    }

    private(set) var mode = Mode.photo
    private(set) var recording = Recording.idle
    private(set) var recordedSeconds = 0
    private(set) var permission = Permission.unknown
    private(set) var zoom: CGFloat = 1
    private(set) var isCapturing = false
    /// 自撮りのフラッシュ代わりに、画面を白く光らせている間 true。
    private(set) var isScreenLit = false
    private(set) var latestSaved: SavedItem?
    /// 画面の文字とアイコンを、持ち方に合わせて回す角度(時計回り、度)。
    private(set) var labelTilt = 0
    var failure: Failure?

    let surface = PreviewSurface()
    let thumbnails = FilterThumbnails()
    let presets: Presets

    @ObservationIgnored private let feed: CameraFeed
    @ObservationIgnored private let store: PreferenceStore
    @ObservationIgnored private let renderer = LookRenderer.shared
    @ObservationIgnored private let recorder = VideoRecorder()
    @ObservationIgnored private var latestFrame: CIImage?
    @ObservationIgnored private var isActive = false
    @ObservationIgnored private var uprightRotation = 0
    private var microphonePermission = Permission.unknown
    @ObservationIgnored private var microphoneTask: Task<Void, Never>?
    @ObservationIgnored private var thumbnailTask: Task<Void, Never>?

    init(
        feed: CameraFeed = CameraModel.defaultFeed(),
        store: PreferenceStore = PreferenceStore(),
        presets: Presets? = nil
    ) {
        self.feed = feed
        self.store = store
        self.presets = presets ?? Presets()
        let saved = store.load()
        look = saved.look
        silent = saved.silent
        microphone = saved.microphone
        aspect = saved.aspect
        position = saved.position
        silentPhotoQuality = saved.silentPhotoQuality
        preferredVideo = saved.video

        let gate = FrameGate()
        let recorder = recorder
        recorder.setLook(look)
        feed.setHandlers(CameraHandlers(
            frame: { [weak self] frame, time in
                let recorded = recorder.append(frame, at: time)
                // 描画が追いつかないときは、古いコマを溜めずに捨てる。
                guard gate.enter() else { return }
                Task { @MainActor in
                    defer { gate.leave() }
                    self?.display(frame, recorded: recorded)
                }
            },
            sound: { recorder.append(sound: $0) },
            rotation: { [weak self] rotation in
                Task { @MainActor in self?.turnLabels(uprightRotation: rotation) }
            },
            interruption: { [weak self] in
                Task { @MainActor in await self?.stopRecording() }
            }
        ))
    }

    private nonisolated static func defaultFeed() -> CameraFeed {
        #if targetEnvironment(simulator)
        return SimulatedCamera()
        #else
        return CameraService()
        #endif
    }

    // MARK: - 開始と停止

    func start() async {
        isActive = true
        if permission != .granted {
            permission = await feed.requestAccess() ? .granted : .denied
        }
        guard permission == .granted, isActive else { return }
        do {
            support = await feed.support(for: position)
            try await feed.start(position: position, request: request)
            // 許可の確認や起動を待つ間に画面を離れていたら、カメラを止め直す。
            if isActive { refreshThumbnailsSoon() } else { feed.stop() }
            updateMicrophone()
        } catch {
            failure = .camera
        }
    }

    func stop() {
        isActive = false
        feed.stop()
        updateMicrophone()
        Task { await stopRecording() }
    }

    // MARK: - 操作

    func setMode(_ mode: Mode) {
        guard mode != self.mode else { return }
        self.mode = mode
        feed.setRequest(request)
        updateMicrophone()
    }

    func flip() async {
        guard recording == .idle else { return }
        let previous = (position, support)
        position = position.flipped
        do {
            support = await feed.support(for: position)
            try await feed.start(position: position, request: request)
            zoom = await feed.setZoom(1)
            refreshThumbnailsSoon()
            save()
        } catch {
            (position, support) = previous
            feed.setRequest(request)
            failure = .camera
        }
    }

    func cycleAspect() {
        guard recording == .idle else { return }
        aspect = aspect.next
        save()
    }

    func setZoom(_ factor: CGFloat) async {
        zoom = await feed.setZoom(factor)
    }

    /// 切り抜き後のプレビューでの位置を、カメラ映像全体での位置に直して渡す。
    func focus(at point: CGPoint) {
        guard let size = latestFrame?.extent.size else { return }
        let crop = aspect.crop(width: size.width, height: size.height)
        feed.focus(at: CGPoint(
            x: (crop.x + point.x * crop.width) / size.width,
            y: (crop.y + point.y * crop.height) / size.height
        ))
    }

    func refreshThumbnails() {
        guard let latestFrame else { return }
        thumbnails.update(from: latestFrame, presets: presets.list)
    }

    /// カメラの起動や切り替えの直後は映像が暗いので、明るさが落ち着いてから見本を作り直す。
    private func refreshThumbnailsSoon() {
        thumbnailTask?.cancel()
        thumbnailTask = Task {
            guard (try? await Task.sleep(for: .milliseconds(700))) != nil else { return }
            refreshThumbnails()
        }
    }

    // MARK: - 画質

    /// 録画に使う設定。
    var videoFormat: VideoFormat { support.resolve(preferredVideo) }

    func setVideoQuality(_ quality: VideoQuality) {
        setVideo(VideoFormat(quality: quality, frameRate: preferredVideo.frameRate))
    }

    func setFrameRate(_ rate: FrameRate) {
        setVideo(VideoFormat(quality: preferredVideo.quality, frameRate: rate))
    }

    private func setVideo(_ format: VideoFormat) {
        guard recording == .idle, format != preferredVideo else { return }
        preferredVideo = format
        save()
        feed.setRequest(request)
    }

    private var request: CaptureRequest {
        switch mode {
        case .photo: .photo(silent: silent, quality: silentPhotoQuality)
        case .video: .video(videoFormat)
        }
    }

    // MARK: - 撮影

    func shoot() async {
        guard !isCapturing, mode == .photo, permission == .granted else { return }
        isCapturing = true
        let look = look
        let aspect = aspect

        let shot: CameraShot
        do {
            shot = try await takeShot()
            isCapturing = false
        } catch {
            isCapturing = false
            failure = .capture
            return
        }

        do {
            let data = try await Self.develop(shot, look: look, aspect: aspect)
            try await PhotoSaver.save(data)
            let image = await UIImage(data: data)?.byPreparingThumbnail(ofSize: CGSize(width: 240, height: 320))
            latestSaved = SavedItem(image: image, isVideo: false)
        } catch PhotoSaver.Failure.denied {
            failure = .saveDenied
        } catch {
            failure = .save
        }
    }

    func clearLatestSaved() {
        latestSaved = nil
    }

    private func takeShot() async throws -> CameraShot {
        guard flash, position == .front else {
            return try await feed.capture(silent: silent, flash: flash)
        }
        isScreenLit = true
        defer { isScreenLit = false }
        // 画面の光に露出が合うまで待つ。
        try await Task.sleep(for: .milliseconds(450))
        return try await feed.capture(silent: silent, flash: false)
    }

    private nonisolated static func develop(_ shot: CameraShot, look: Look, aspect: AspectRatio) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            let renderer = LookRenderer.shared
            let image = shot.image
                .movedToOrigin
                .cropped(to: aspect)
                .rotatedClockwise(degrees: shot.uprightRotation)
            let finished = renderer.render(image, with: look, grainOffset: .randomGrain())
            guard let data = renderer.jpeg(from: finished) else { throw CameraError.captureFailed }
            return data
        }.value
    }

    // MARK: - 録画

    var isRecording: Bool { recording == .running }
    var isMicrophoneOn: Bool { microphone && microphonePermission != .denied }

    func toggleMicrophone() {
        guard recording == .idle else { return }
        if microphonePermission == .denied {
            failure = .microphoneDenied
            return
        }
        microphone.toggle()
        save()
        updateMicrophone()
    }

    func startRecording() async {
        guard recording == .idle, mode == .video, permission == .granted else { return }
        recording = .preparing
        // 録り終えてから保存できないと困るので、許可は先に確かめる。
        let canSave = await PhotoSaver.requestAccess()
        // 写真から切り替えた直後でも、マイクが入ってから録り始める。
        await microphoneTask?.value
        await feed.waitForSetup()
        guard canSave, isActive, mode == .video else {
            recording = .idle
            if !canSave { failure = .saveDenied }
            return
        }
        latestSaved = nil
        recordedSeconds = 0
        recorder.start(
            aspect: aspect, uprightRotation: uprightRotation, format: videoFormat, expectsSound: usesMicrophone
        )
        recording = .running
        updateLight()
        // 録画中に画面が自動で消えると、そこで録画が止まってしまう。
        UIApplication.shared.isIdleTimerDisabled = true
    }

    func stopRecording() async {
        guard isRecording else { return }
        recording = .saving
        defer { recording = .idle }
        UIApplication.shared.isIdleTimerDisabled = false
        updateLight()
        // アプリを離れたときも、書き終えるまで待ってもらう。
        let background = BackgroundTime()
        defer { background.end() }
        do {
            let (url, firstFrame) = try await recorder.finish()
            defer { try? FileManager.default.removeItem(at: url) }
            let probe = await Self.probe(url)
            try await PhotoSaver.saveVideo(at: url)
            latestSaved = SavedItem(image: await Self.thumbnail(of: firstFrame), probe: probe, isVideo: true)
        } catch VideoRecorder.Failure.empty {
            // 最初のコマが届く前に止めたので、残すものがない。
            failure = .tooShort
        } catch PhotoSaver.Failure.denied {
            failure = .saveDenied
        } catch {
            failure = .save
        }
    }

    private var usesMicrophone: Bool {
        mode == .video && isActive && permission == .granted && microphone && microphonePermission == .granted
    }

    /// マイクは動画のときだけ使う。写真では、使用中の印も出さず、再生中の音楽も止めない。
    private func updateMicrophone() {
        guard mode == .video, isActive, permission == .granted, microphone, microphonePermission == .unknown else {
            feed.setMicrophone(usesMicrophone)
            return
        }
        microphoneTask = Task {
            microphonePermission = await feed.requestMicrophoneAccess() ? .granted : .denied
            feed.setMicrophone(usesMicrophone)
        }
    }

    private func updateLight() {
        feed.setLight(isRecording && flash && position == .back)
    }

    /// 調査用: 以前の方法で画像を作れるか。
    private nonisolated static func probe(_ url: URL) async -> String {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.maximumSize = CGSize(width: 320, height: 320)
        do {
            _ = try await generator.image(at: .zero)
            return "old way ok"
        } catch {
            return "old way failed: \(error as NSError)"
        }
    }

    private nonisolated static func thumbnail(of frame: CIImage?) async -> UIImage? {
        frame.flatMap { LookRenderer.shared.cgImage(from: $0.scaledDown(toFit: 320)) }.map { UIImage(cgImage: $0) }
    }

    // MARK: - 映像

    private func turnLabels(uprightRotation: Int) {
        self.uprightRotation = uprightRotation
        let tilt = CaptureGeometry.labelTilt(uprightRotation: uprightRotation, from: labelTilt)
        if tilt != labelTilt { labelTilt = tilt }
    }

    private func display(_ frame: CIImage, recorded: CIImage?) {
        guard isActive else { return }
        let isFirst = latestFrame == nil
        latestFrame = frame
        if isFirst { refreshThumbnails() }
        surface.show(recorded ?? renderer.render(
            // 高画質の映像でも、画面に出す分は軽くする。
            frame.cropped(to: aspect).scaledDown(toFit: 1920, highQuality: false),
            with: look, grainOffset: .randomGrain()
        ))
        guard isRecording else { return }
        let seconds = Int(recorder.seconds)
        if seconds != recordedSeconds { recordedSeconds = seconds }
        // 空き容量がなくなったときなど。
        if recorder.hasFailed { Task { await stopRecording() } }
    }

    private func save() {
        store.save(Preferences(
            look: look, silent: silent, microphone: microphone, aspect: aspect, position: position,
            silentPhotoQuality: silentPhotoQuality, video: preferredVideo
        ))
    }
}

extension CGPoint {
    static func randomGrain() -> CGPoint {
        CGPoint(x: Int.random(in: 0..<512), y: Int.random(in: 0..<512))
    }
}

/// アプリを離れた後も、作業を終えるまで少しだけ動かしてもらう。
@MainActor
private final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() {
        id = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// 同時に描画するコマを 1 つに絞る。
private final class FrameGate: @unchecked Sendable {
    private let lock = NSLock()
    private var isBusy = false

    func enter() -> Bool {
        lock.withLock {
            guard !isBusy else { return false }
            isBusy = true
            return true
        }
    }

    func leave() {
        lock.withLock { isBusy = false }
    }
}
