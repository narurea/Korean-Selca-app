import CoreImage
import CoreMedia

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

/// カメラから届くもの。どれも任意のスレッドから呼ばれる。
struct CameraHandlers: Sendable {
    /// 縦向きに揃えた映像と、その時刻。
    var frame: @Sendable (CIImage, CMTime) -> Void = { _, _ in }
    /// マイクの音。時刻の基準は映像と同じ。
    var sound: @Sendable (CMSampleBuffer) -> Void = { _ in }
    /// 端末の持ち方が変わると、`CameraShot.uprightRotation` と同じ角度が届く。
    var rotation: @Sendable (Int) -> Void = { _ in }
    /// 電話の着信などで、映像が止まった。
    var interruption: @Sendable () -> Void = {}
}

/// 映像の供給元。実機では `CameraService`、シミュレータでは `SimulatedCamera` が担当する。
protocol CameraFeed: AnyObject, Sendable {
    func setHandlers(_ handlers: CameraHandlers)
    func requestAccess() async -> Bool
    func requestMicrophoneAccess() async -> Bool
    func start(position: CameraPosition) async throws
    func stop()
    /// 静音のときは映像の 1 コマを使うので、シャッター音が鳴らない。
    func capture(silent: Bool, flash: Bool) async throws -> CameraShot
    func setMicrophone(_ isOn: Bool)
    /// 先に頼んだ切り替えが終わるまで待つ。
    func waitForSetup() async
    /// 録画中に背面のライトを点ける。
    func setLight(_ isOn: Bool)
    /// 実際に設定した倍率を返す。
    func setZoom(_ factor: CGFloat) async -> CGFloat
    /// プレビュー上の位置(左上が原点、0...1)に合わせる。
    func focus(at point: CGPoint)
}
