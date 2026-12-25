import Foundation

/// 仕上がりの設定ひとそろい。カメラと編集の両方で使い、前回の設定としても保存する。
public struct Look: Equatable, Sendable {
    public static let original = Look()
    public static let intensityRange = 0...100

    /// `nil` はフィルターなし。
    public var filterID: String?
    public var intensity: Int
    public var effects: Effects

    public init(filterID: String? = nil, intensity: Int = 100, effects: Effects = Effects()) {
        self.filterID = filterID
        self.intensity = intensity
        self.effects = effects
    }

    public var filter: PhotoFilter? { PhotoFilter.find(filterID) }

    /// 写真に何も変化を加えない設定か。
    public var isOriginal: Bool {
        (filter == nil || intensity == 0) && effects == Effects()
    }

    public struct Effects: Equatable, Sendable {
        public var soft: Int
        public var glow: Int
        public var grain: Int
        public var brightness: Int

        public init(soft: Int = 0, glow: Int = 0, grain: Int = 0, brightness: Int = 0) {
            self.soft = soft
            self.glow = glow
            self.grain = grain
            self.brightness = brightness
        }

        public subscript(effect: Effect) -> Int {
            get {
                switch effect {
                case .soft: soft
                case .glow: glow
                case .grain: grain
                case .brightness: brightness
                }
            }
            set {
                let value = min(max(newValue, effect.range.lowerBound), effect.range.upperBound)
                switch effect {
                case .soft: soft = value
                case .glow: glow = value
                case .grain: grain = value
                case .brightness: brightness = value
                }
            }
        }
    }
}

public enum Effect: String, CaseIterable, Identifiable, Sendable {
    case soft
    case glow
    case grain
    case brightness

    public var id: String { rawValue }

    public var range: ClosedRange<Int> {
        self == .brightness ? -50...50 : 0...100
    }
}

// MARK: - 保存

extension Look: Codable {
    private enum CodingKeys: String, CodingKey {
        case filterID, intensity, effects
    }

    /// 古い版や壊れた保存データでも起動できるよう、欠けた値と範囲外の値を補正する。
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let savedID = try container.decodeIfPresent(String.self, forKey: .filterID)
        filterID = PhotoFilter.find(savedID)?.id
        let savedIntensity = try container.decodeIfPresent(Int.self, forKey: .intensity) ?? 100
        intensity = min(max(savedIntensity, Look.intensityRange.lowerBound), Look.intensityRange.upperBound)
        effects = try container.decodeIfPresent(Effects.self, forKey: .effects) ?? Effects()
    }
}

extension Look.Effects: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKey.self)
        self.init()
        for effect in Effect.allCases {
            self[effect] = try container.decodeIfPresent(Int.self, forKey: CodingKey(effect)) ?? 0
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKey.self)
        for effect in Effect.allCases {
            try container.encode(self[effect], forKey: CodingKey(effect))
        }
    }

    private struct CodingKey: Swift.CodingKey {
        let stringValue: String
        var intValue: Int? { nil }

        init(_ effect: Effect) { stringValue = effect.rawValue }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }
}
