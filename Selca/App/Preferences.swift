import Foundation
import SelcaEngine

/// 次に起動したときに引き継ぐ撮影設定。
struct Preferences: Codable, Equatable {
    var look = Look.original
    var silent = true
    var microphone = true
    var aspect = AspectRatio.portrait4x3
    var position = CameraPosition.front
    var silentPhotoQuality = SilentPhotoQuality.standard
    var video = VideoFormat()
}

extension Preferences {
    /// 前の版で保存した設定には新しい項目がないので、ある分だけ引き継ぐ。
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        look = try saved.decodeIfPresent(Look.self, forKey: .look) ?? look
        silent = try saved.decodeIfPresent(Bool.self, forKey: .silent) ?? silent
        microphone = try saved.decodeIfPresent(Bool.self, forKey: .microphone) ?? microphone
        aspect = try saved.decodeIfPresent(AspectRatio.self, forKey: .aspect) ?? aspect
        position = try saved.decodeIfPresent(CameraPosition.self, forKey: .position) ?? position
        silentPhotoQuality = try saved.decodeIfPresent(SilentPhotoQuality.self, forKey: .silentPhotoQuality)
            ?? silentPhotoQuality
        video = try saved.decodeIfPresent(VideoFormat.self, forKey: .video) ?? video
    }
}

struct PreferenceStore {
    private static let key = "preferences.v1"
    var defaults = UserDefaults.standard

    func load() -> Preferences {
        guard let data = defaults.data(forKey: Self.key),
              let saved = try? JSONDecoder().decode(Preferences.self, from: data)
        else { return Preferences() }
        return saved
    }

    func save(_ preferences: Preferences) {
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
