import Foundation
import SelcaEngine

/// 次に起動したときに引き継ぐ撮影設定。
struct Preferences: Codable, Equatable {
    var look = Look.original
    var silent = true
    var aspect = AspectRatio.portrait4x3
    var position = CameraPosition.front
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
