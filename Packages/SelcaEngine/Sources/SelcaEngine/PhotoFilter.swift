import Foundation

public struct PhotoFilter: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let caption: String
    public let recipe: FilterRecipe

    public init(id: String, name: String, caption: String, recipe: FilterRecipe) {
        self.id = id
        self.name = name
        self.caption = caption
        self.recipe = recipe
    }
}

extension PhotoFilter {
    /// 新しいフィルターはここに足す。`id` は保存データに残るので、公開後は変えない。
    public static let all: [PhotoFilter] = [
        PhotoFilter(
            id: "mallow", name: "mallow", caption: "ふわっと白いミルク肌",
            recipe: FilterRecipe(
                exposure: 0.35, midtones: 0.22, contrast: -0.18, fade: 0.32,
                saturation: -0.14, temperature: -0.08, tint: 0.12,
                highlights: .init(RGB(1, 0.94, 0.95), amount: 0.35),
                hues: [.skin(shift: -5, saturation: -0.12, lightness: 0.10), .greens(saturation: -0.3)]
            )
        ),
        PhotoFilter(
            id: "ichigo", name: "ichigo", caption: "いちごミルクのピンク",
            recipe: FilterRecipe(
                exposure: 0.26, midtones: 0.16, contrast: -0.08, fade: 0.28,
                saturation: -0.04, temperature: 0.02, tint: 0.42,
                shadows: .init(RGB(0.75, 0.45, 0.60), amount: 0.16),
                highlights: .init(RGB(1, 0.82, 0.88), amount: 0.34),
                hues: [.skin(shift: -8, saturation: -0.20, lightness: 0.10), .reds(saturation: -0.22, lightness: 0.06), .greens(shift: 14, saturation: -0.35)]
            )
        ),
        PhotoFilter(
            id: "snow", name: "snow", caption: "青みで抜ける透明感",
            recipe: FilterRecipe(
                exposure: 0.32, midtones: 0.14, contrast: 0.10, fade: 0.12,
                saturation: -0.14, temperature: -0.80, tint: 0.22,
                shadows: .init(RGB(0.40, 0.50, 0.74), amount: 0.24),
                highlights: .init(RGB(0.90, 0.95, 1), amount: 0.30),
                hues: [.skin(shift: -9, saturation: -0.18, lightness: 0.12), .reds(saturation: -0.12)]
            )
        ),
        PhotoFilter(
            id: "custard", name: "custard", caption: "あたたかいクリーム色",
            recipe: FilterRecipe(
                exposure: 0.20, midtones: 0.12, contrast: -0.08, fade: 0.26,
                saturation: -0.06, temperature: 0.46, tint: -0.02,
                highlights: .init(RGB(1, 0.92, 0.72), amount: 0.32),
                hues: [.skin(shift: 2, saturation: -0.10, lightness: 0.07), .blues(shift: -14, saturation: -0.35)]
            )
        ),
        PhotoFilter(
            id: "apricot", name: "apricot", caption: "血色感のあるコーラル",
            recipe: FilterRecipe(
                exposure: 0.22, midtones: 0.10, contrast: 0.06, fade: 0.16,
                saturation: -0.06, temperature: 0.20, tint: 0.20,
                highlights: .init(RGB(1, 0.86, 0.78), amount: 0.30),
                hues: [.skin(shift: -5, saturation: -0.08, lightness: 0.08), .reds(shift: 5, saturation: -0.16, lightness: 0.05), .greens(shift: -10, saturation: -0.2)]
            )
        ),
        PhotoFilter(
            id: "seoul", name: "seoul", caption: "くすみグレーの街",
            recipe: FilterRecipe(
                exposure: -0.02, midtones: 0.02, contrast: 0.24, fade: 0.36,
                saturation: -0.52, temperature: -0.22, tint: 0.04,
                shadows: .init(RGB(0.42, 0.50, 0.60), amount: 0.26),
                hues: [.skin(shift: -4, saturation: 0.14, lightness: 0.06)]
            )
        ),
        PhotoFilter(
            id: "linen", name: "linen", caption: "素肌っぽいベージュ",
            recipe: FilterRecipe(
                exposure: 0.14, midtones: 0.10, contrast: -0.04, fade: 0.18,
                saturation: -0.20, temperature: 0.14, tint: 0.05,
                highlights: .init(RGB(0.98, 0.93, 0.86), amount: 0.28),
                hues: [.skin(shift: -2, saturation: -0.06, lightness: 0.05), .blues(saturation: -0.3), .greens(saturation: -0.25)]
            )
        ),
        PhotoFilter(
            id: "mocha", name: "mocha", caption: "深煎りのブラウン",
            recipe: FilterRecipe(
                exposure: -0.10, midtones: -0.06, contrast: 0.22, fade: 0.26,
                saturation: -0.30, temperature: 0.34, tint: 0.06,
                shadows: .init(RGB(0.56, 0.42, 0.34), amount: 0.34),
                highlights: .init(RGB(0.98, 0.90, 0.78), amount: 0.28),
                hues: [.blues(shift: -20, saturation: -0.5), .greens(shift: -24, saturation: -0.4)]
            )
        ),
        PhotoFilter(
            id: "sage", name: "sage", caption: "くすみグリーンのフィルム",
            recipe: FilterRecipe(
                exposure: 0.06, midtones: 0.06, contrast: 0.12, fade: 0.32,
                saturation: -0.18, temperature: 0.04, tint: -0.26,
                shadows: .init(RGB(0.36, 0.54, 0.48), amount: 0.30),
                highlights: .init(RGB(0.98, 0.95, 0.80), amount: 0.24),
                hues: [.skin(shift: -5, saturation: 0.04, lightness: 0.04), .greens(shift: 12, saturation: -0.15)]
            )
        ),
        PhotoFilter(
            id: "lilac", name: "lilac", caption: "夕暮れのラベンダー",
            recipe: FilterRecipe(
                exposure: 0.10, midtones: 0.10, contrast: -0.04, fade: 0.30,
                saturation: -0.10, temperature: -0.24, tint: 0.40,
                shadows: .init(RGB(0.50, 0.40, 0.74), amount: 0.34),
                highlights: .init(RGB(0.97, 0.87, 0.97), amount: 0.26),
                hues: [.skin(shift: -6, saturation: -0.08, lightness: 0.07), .greens(shift: 20, saturation: -0.4)]
            )
        ),
        PhotoFilter(
            id: "digi", name: "digi", caption: "2000年代のデジカメ",
            recipe: FilterRecipe(
                exposure: 0.18, midtones: -0.04, contrast: 0.42, fade: 0.08,
                saturation: 0.12, temperature: -0.22, tint: -0.06,
                shadows: .init(RGB(0.38, 0.48, 0.66), amount: 0.20),
                highlights: .init(RGB(0.92, 0.98, 0.98), amount: 0.24),
                hues: [.skin(shift: -4, saturation: -0.08, lightness: 0.08), .blues(shift: -8, saturation: 0.1)]
            )
        ),
        PhotoFilter(
            id: "mono", name: "mono", caption: "やわらかいモノクロ",
            recipe: FilterRecipe(
                exposure: 0.12, midtones: 0.06, contrast: 0.20, fade: 0.24,
                saturation: -1,
                hues: []
            )
        ),
    ]

    public static func find(_ id: String?) -> PhotoFilter? {
        guard let id else { return nil }
        return all.first { $0.id == id }
    }
}
