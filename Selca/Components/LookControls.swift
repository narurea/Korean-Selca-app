import SelcaEngine
import SwiftUI

extension Effect {
    var title: String {
        switch self {
        case .soft: "ふんわり"
        case .glow: "にじみ"
        case .grain: "粒子"
        case .brightness: "明るさ"
        }
    }

    var systemImage: String {
        switch self {
        case .soft: "cloud"
        case .glow: "sparkles"
        case .grain: "circle.dotted"
        case .brightness: "sun.max"
        }
    }
}

/// フィルターの一覧と、強さの目盛り。
struct FilterControls: View {
    @Binding var look: Look
    let thumbnails: FilterThumbnails

    var body: some View {
        VStack(spacing: 6) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        cell(id: nil, name: "original")
                        ForEach(PhotoFilter.all) { filter in
                            cell(id: filter.id, name: filter.name)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .onAppear { proxy.scrollTo(look.filterID ?? FilterThumbnails.originalID, anchor: .center) }
            }
            .frame(height: 74)

            RulerSlider(title: "フィルターの強さ", value: $look.intensity, range: Look.intensityRange)
                .opacity(look.filterID == nil ? 0.3 : 1)
                .disabled(look.filterID == nil)
        }
    }

    private func cell(id: String?, name: String) -> some View {
        let key = id ?? FilterThumbnails.originalID
        let isSelected = look.filterID == id
        return Button {
            guard !isSelected else { return }
            look.filterID = id
            look.intensity = 100
        } label: {
            ZStack(alignment: .bottom) {
                if let image = thumbnails.images[Look(filterID: id)] {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Theme.surface
                }
                caption(name, intensity: isSelected && id != nil ? look.intensity : nil)
                    .turnsWithDevice()
            }
            .frame(width: 70, height: 70)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Theme.accent, lineWidth: isSelected ? 2.5 : 0)
            }
        }
        .buttonStyle(.plain)
        .id(key)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("filter.\(key)")
    }

    private func caption(_ name: String, intensity: Int?) -> some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [.clear, .black.opacity(0.5)], startPoint: .center, endPoint: .bottom)
            if let intensity {
                Text(intensity, format: .number)
                    .font(.system(size: 19, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.black.opacity(0.4))
            }
            Text(verbatim: name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.bottom, 6)
        }
        .frame(width: 70, height: 70)
    }
}

/// エフェクトの選択と、量の目盛り。
struct EffectControls: View {
    @Binding var look: Look
    @State private var selected = Effect.soft

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                ForEach(Effect.allCases) { effect in
                    cell(effect)
                }
            }
            .frame(height: 74)

            RulerSlider(title: selected.title, value: $look.effects[selected], range: selected.range)
                // 種類ごとに作り直し、ドラッグ途中の値が別のエフェクトへ移らないようにする。
                .id(selected)
        }
    }

    private func cell(_ effect: Effect) -> some View {
        let isSelected = selected == effect
        let value = look.effects[effect]
        return Button {
            selected = effect
        } label: {
            VStack(spacing: 5) {
                Group {
                    if value == 0 {
                        Image(systemName: effect.systemImage).font(.system(size: 19))
                    } else {
                        Text(value, format: .number.sign(strategy: effect.range.lowerBound < 0 ? .always() : .automatic))
                            .font(.system(size: 17, weight: .semibold).monospacedDigit())
                    }
                }
                .frame(height: 24)
                Text(effect.title).font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(Theme.ink)
            .turnsWithDevice()
            .frame(width: 74, height: 70)
            .background(isSelected ? Color.white : Theme.surface, in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Theme.accent, lineWidth: isSelected ? 2 : 0)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(effect.title)
        .accessibilityValue(Text(value, format: .number))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("effect.\(effect.rawValue)")
    }
}
