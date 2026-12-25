import SelcaEngine
import SwiftUI

/// 操作の結果を短く伝える文。
struct Notice: Equatable {
    let id = UUID()
    let title: String
    let caption: String
}

/// プリセットの 5 つの枠。タップで呼び出し、「＋」で今の設定を登録し、長押しで上書きと削除をする。
struct PresetBar: View {
    @Binding var look: Look
    let presets: Presets
    let thumbnails: FilterThumbnails
    let notify: (Notice) -> Void

    @State private var tapCount = 0

    private let side: CGFloat = 48
    private let shape = RoundedRectangle(cornerRadius: 13)

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(presets.list.looks.enumerated()), id: \.element) { index, preset in
                cell(preset, index: index)
            }
            if !presets.list.isFull {
                addButton
                ForEach(presets.list.looks.count + 1..<PresetList.limit, id: \.self) { _ in
                    slot.foregroundStyle(Theme.muted.opacity(0.3))
                }
            }
        }
        .frame(height: side)
        .animation(.easeOut(duration: 0.2), value: presets.list)
        .sensoryFeedback(.selection, trigger: tapCount)
        .sensoryFeedback(.success, trigger: presets.list)
    }

    /// 調査用: 標準の「タップで実行、長押しでメニュー」の部品を使う形。
    @ViewBuilder
    private func cell(_ preset: Look, index: Int) -> some View {
        if CommandLine.arguments.contains("-presetMenu") {
            menuCell(preset, index: index)
        } else {
            contextCell(preset, index: index)
        }
    }

    private func menuCell(_ preset: Look, index: Int) -> some View {
        let isSelected = look == preset
        return Menu {
            Button("今の設定で上書き", systemImage: "square.and.arrow.down") {
                guard presets.list.replace(preset, with: look) else { return }
                notify(Notice(title: "上書きしました", caption: "\(look.shortName)  \(look.summary)"))
            }
            .disabled(!presets.list.accepts(look))
            Button("削除", systemImage: "trash", role: .destructive) {
                presets.list.remove(preset)
            }
        } label: {
            ZStack {
                if let image = thumbnails.images[preset] {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Theme.surface
                }
                ZStack(alignment: .bottom) {
                    LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
                    Text(verbatim: preset.shortName)
                        .font(.system(size: 10, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 2)
                        .padding(.bottom, 4)
                }
                .turnsWithDevice()
            }
            .frame(width: side, height: side)
            .clipShape(shape)
            .overlay { shape.strokeBorder(Theme.accent, lineWidth: isSelected ? 2.5 : 0) }
            .contentShape(shape)
        } primaryAction: {
            tapCount += 1
            look = isSelected ? .original : preset
            notify(Notice(title: look.shortName, caption: look.summary))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuOrder(.fixed)
        .accessibilityLabel(Text(verbatim: "プリセット\(index + 1)、\(preset.shortName)"))
        .accessibilityValue(Text(verbatim: preset.summary))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("preset.\(index)")
    }

    private func contextCell(_ preset: Look, index: Int) -> some View {
        let isSelected = look == preset
        return Button {
            tapCount += 1
            // 選んでいるものをもう一度タップすると、加工なしに戻る。
            look = isSelected ? .original : preset
            notify(Notice(title: look.shortName, caption: look.summary))
        } label: {
            ZStack {
                if let image = thumbnails.images[preset] {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Theme.surface
                }
                ZStack(alignment: .bottom) {
                    LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
                    Text(verbatim: preset.shortName)
                        .font(.system(size: 10, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 2)
                        .padding(.bottom, 4)
                }
                .turnsWithDevice()
            }
            .frame(width: side, height: side)
            .clipShape(shape)
            .overlay { shape.strokeBorder(Theme.accent, lineWidth: isSelected ? 2.5 : 0) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .contentShape(.contextMenuPreview, shape)
        .contextMenu {
            Button("今の設定で上書き", systemImage: "square.and.arrow.down") {
                guard presets.list.replace(preset, with: look) else { return }
                notify(Notice(title: "上書きしました", caption: "\(look.shortName)  \(look.summary)"))
            }
            .disabled(!presets.list.accepts(look))
            Button("削除", systemImage: "trash", role: .destructive) {
                presets.list.remove(preset)
            }
        }
        .accessibilityLabel(Text(verbatim: "プリセット\(index + 1)、\(preset.shortName)"))
        .accessibilityValue(Text(verbatim: preset.summary))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("preset.\(index)")
    }

    private var addButton: some View {
        let canAdd = presets.list.accepts(look)
        return Button {
            if presets.list.add(look) {
                notify(Notice(title: "登録しました", caption: "長押しで上書きと削除ができます"))
            } else if look.isOriginal {
                notify(Notice(title: "プリセット", caption: "フィルターやエフェクトを選んでから登録できます"))
            } else {
                notify(Notice(title: "登録済みです", caption: "\(look.shortName)  \(look.summary)"))
            }
        } label: {
            slot
                .overlay {
                    Image(systemName: "plus").font(.system(size: 17, weight: .semibold))
                }
                .foregroundStyle(canAdd ? Theme.accent : Theme.muted.opacity(0.6))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("今の設定をプリセットに登録")
        .accessibilityIdentifier("preset.add")
    }

    private var slot: some View {
        shape
            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            .frame(width: side, height: side)
    }
}

extension Look {
    /// 小さな枠に収まる名前。フィルターがなければ、使っているエフェクトの名前。
    var shortName: String {
        filter?.name ?? Effect.allCases.first { effects[$0] != 0 }?.title ?? "original"
    }

    var summary: String {
        var parts: [String] = []
        if filter != nil { parts.append("強さ \(intensity)") }
        for effect in Effect.allCases where effects[effect] != 0 {
            parts.append("\(effect.title) \(effects[effect])")
        }
        return parts.isEmpty ? "加工なし" : parts.joined(separator: "・")
    }
}
