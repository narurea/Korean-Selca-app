import Foundation
import Observation
import SelcaEngine

/// 登録したプリセット。カメラと編集の画面で共有し、変えるたびに保存する。
@MainActor
@Observable
final class Presets {
    private static let key = "presets.v1"

    var list: PresetList {
        didSet { if list != oldValue { save() } }
    }
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Look].self, from: $0) }
        list = PresetList(saved ?? [])
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(list.looks) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
