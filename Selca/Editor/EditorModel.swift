import CoreImage
import Observation
import Photos
import SelcaEngine

@MainActor
@Observable
final class EditorModel {
    enum State {
        case loading, ready, failed
    }

    enum Failure: Identifiable {
        case denied, save
        var id: Self { self }
    }

    var look = Look.original {
        didSet { if look != oldValue { redraw() } }
    }
    /// 押している間だけ元の写真を見せる。
    var isComparing = false {
        didSet { if isComparing != oldValue { redraw() } }
    }
    var failure: Failure?
    private(set) var state = State.loading
    private(set) var isSaving = false
    private(set) var aspectRatio: CGFloat = 1

    let surface = PreviewSurface()
    let thumbnails = FilterThumbnails()
    let presets: Presets

    @ObservationIgnored private let asset: PHAsset
    @ObservationIgnored private var original: CIImage?
    @ObservationIgnored private var preview: CIImage?
    private var savedLook = Look.original

    init(asset: PHAsset, presets: Presets) {
        self.asset = asset
        self.presets = presets
    }

    var hasUnsavedChanges: Bool { look != savedLook && !look.isOriginal }

    func load() async {
        guard state != .ready else { return }
        guard let data = await PhotoLoader.originalData(for: asset),
              let (original, preview) = await Self.decode(data)
        else {
            state = .failed
            return
        }
        self.original = original
        self.preview = preview
        aspectRatio = preview.extent.width / preview.extent.height
        state = .ready
        refreshThumbnails()
        redraw()
    }

    func refreshThumbnails() {
        guard let preview else { return }
        thumbnails.update(from: preview, presets: presets.list)
    }

    /// 元の写真は残し、仕上げた写真を新しく保存する。
    func save() async -> Bool {
        guard let original, !isSaving else { return false }
        isSaving = true
        defer { isSaving = false }
        let look = look
        do {
            let data = try await Self.develop(original, look: look)
            try await PhotoSaver.save(data)
            savedLook = look
            return true
        } catch PhotoSaver.Failure.denied {
            failure = .denied
        } catch {
            failure = .save
        }
        return false
    }

    private func redraw() {
        guard let preview else { return }
        surface.show(isComparing ? preview : LookRenderer.shared.render(preview, with: look))
    }

    /// 操作中に毎回デコードと縮小をしないよう、プレビュー用の画像はここで確定させる。
    private nonisolated static func decode(_ data: Data) async -> (CIImage, CIImage)? {
        await Task.detached(priority: .userInitiated) {
            guard let image = CIImage(data: data, options: [.applyOrientationProperty: true])?.movedToOrigin,
                  let small = LookRenderer.shared.cgImage(from: image.scaledDown(toFit: 1600))
            else { return nil }
            return (image, CIImage(cgImage: small))
        }.value
    }

    private nonisolated static func develop(_ image: CIImage, look: Look) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            let renderer = LookRenderer.shared
            guard let data = renderer.jpeg(from: renderer.render(image, with: look)) else {
                throw CameraError.captureFailed
            }
            return data
        }.value
    }
}
