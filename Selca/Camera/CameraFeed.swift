import CoreImage

enum CameraPosition: String, Codable, Sendable {
    case front
    case back

    var flipped: CameraPosition { self == .front ? .back : .front }
}

struct CameraShot: Sendable {
    /// 端末を縦に持った向きの画像。自撮りはプレビューと同じ左右反転。
    let image: CIImage
    /// 正しい向きにするための回転(時計回り、度)。
    let uprightRotation: Int
}

enum CameraError: Error {
    case unavailable
    case captureFailed
}

/// 映像の供給元。実機では `CameraService`、シミュレータでは `SimulatedCamera` が担当する。
protocol CameraFeed: AnyObject, Sendable {
    /// 縦向きに揃えた映像が届く。任意のスレッドから呼ばれる。
    func setFrameHandler(_ handler: @escaping @Sendable (CIImage) -> Void)
    /// 端末の持ち方が変わると、`CameraShot.uprightRotation` と同じ角度が届く。任意のスレッドから呼ばれる。
    func setRotationHandler(_ handler: @escaping @Sendable (Int) -> Void)
    func requestAccess() async -> Bool
    func start(position: CameraPosition) async throws
    func stop()
    /// 静音のときは映像の 1 コマを使うので、シャッター音が鳴らない。
    func capture(silent: Bool, flash: Bool) async throws -> CameraShot
    /// 実際に設定した倍率を返す。
    func setZoom(_ factor: CGFloat) async -> CGFloat
    /// プレビュー上の位置(左上が原点、0...1)に合わせる。
    func focus(at point: CGPoint)
}
