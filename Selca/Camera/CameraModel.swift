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

    enum Failure: Identifiable {
        case camera, capture, saveDenied, save
        var id: Self { self }
    }

    var look: Look {
        didSet { if look != oldValue { save() } }
    }
    var silent: Bool {
        didSet { if silent != oldValue { save() } }
    }
    private(set) var aspect: AspectRatio
    private(set) var position: CameraPosition
    var flash = false

    private(set) var permission = Permission.unknown
    private(set) var zoom: CGFloat = 1
    private(set) var isCapturing = false
    /// 自撮りのフラッシュ代わりに、画面を白く光らせている間 true。
    private(set) var isScreenLit = false
    private(set) var latestPhoto: UIImage?
    /// 画面の文字とアイコンを、持ち方に合わせて回す角度(時計回り、度)。
    private(set) var labelTilt = 0
    var failure: Failure?

    let surface = PreviewSurface()
    let thumbnails = FilterThumbnails()
    let presets: Presets

    @ObservationIgnored private let feed: CameraFeed
    @ObservationIgnored private let store: PreferenceStore
    @ObservationIgnored private let renderer = LookRenderer.shared
    @ObservationIgnored private var latestFrame: CIImage?
    @ObservationIgnored private var isActive = false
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
        aspect = saved.aspect
        position = saved.position

        let gate = FrameGate()
        feed.setFrameHandler { [weak self] frame in
            // 描画が追いつかないときは、古いコマを溜めずに捨てる。
            guard gate.enter() else { return }
            Task { @MainActor in
                defer { gate.leave() }
                self?.display(frame)
            }
        }
        feed.setRotationHandler { [weak self] rotation in
            Task { @MainActor in self?.turnLabels(uprightRotation: rotation) }
        }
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
            try await feed.start(position: position)
            // 許可の確認や起動を待つ間に画面を離れていたら、カメラを止め直す。
            if isActive { refreshThumbnailsSoon() } else { feed.stop() }
        } catch {
            failure = .camera
        }
    }

    func stop() {
        isActive = false
        feed.stop()
    }

    // MARK: - 操作

    func flip() async {
        let previous = position
        position = position.flipped
        do {
            try await feed.start(position: position)
            zoom = await feed.setZoom(1)
            refreshThumbnailsSoon()
            save()
        } catch {
            position = previous
            failure = .camera
        }
    }

    func cycleAspect() {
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

    // MARK: - 撮影

    func shoot() async {
        guard !isCapturing, permission == .granted else { return }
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
            latestPhoto = await UIImage(data: data)?.byPreparingThumbnail(ofSize: CGSize(width: 240, height: 320))
        } catch PhotoSaver.Failure.denied {
            failure = .saveDenied
        } catch {
            failure = .save
        }
    }

    func clearLatestPhoto() {
        latestPhoto = nil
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

    private func turnLabels(uprightRotation: Int) {
        let tilt = CaptureGeometry.labelTilt(uprightRotation: uprightRotation, from: labelTilt)
        if tilt != labelTilt { labelTilt = tilt }
    }

    private func display(_ frame: CIImage) {
        guard isActive else { return }
        let isFirst = latestFrame == nil
        latestFrame = frame
        if isFirst { refreshThumbnails() }
        surface.show(renderer.render(frame.cropped(to: aspect), with: look, grainOffset: .randomGrain()))
    }

    private func save() {
        store.save(Preferences(look: look, silent: silent, aspect: aspect, position: position))
    }
}

extension CGPoint {
    static func randomGrain() -> CGPoint {
        CGPoint(x: Int.random(in: 0..<512), y: Int.random(in: 0..<512))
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
