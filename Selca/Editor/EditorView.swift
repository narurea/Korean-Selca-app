import Photos
import SelcaEngine
import SwiftUI

struct EditorView: View {
    private enum Tool {
        case filters, effects, presets
    }

    @State private var model: EditorModel
    @State private var tool = Tool.filters
    @State private var isConfirmingDiscard = false
    @State private var saveCount = 0
    @State private var notice: Notice?

    @Environment(\.dismiss) private var dismiss

    init(asset: PHAsset, presets: Presets) {
        _model = State(initialValue: EditorModel(asset: asset, presets: presets))
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            photo
            tools
        }
        .background(Theme.background.ignoresSafeArea())
        .task { await model.load() }
        .onChange(of: model.presets.list) { model.refreshThumbnails() }
        .sensoryFeedback(.success, trigger: saveCount)
        .confirmationDialog("編集内容を保存していません", isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
            Button("保存せずに戻る", role: .destructive) { dismiss() }
            Button("編集を続ける", role: .cancel) {}
        }
        .alert(item: $model.failure) { failure in
            switch failure {
            case .denied:
                Alert(title: Text("写真を保存できません"), message: Text("設定アプリで写真への追加を許可してください。"))
            case .save:
                Alert(title: Text("保存できませんでした"), message: Text("空き容量を確認して、もう一度お試しください。"))
            }
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                if model.hasUnsavedChanges { isConfirmingDiscard = true } else { dismiss() }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 19, weight: .medium))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("戻る")
            .accessibilityIdentifier("editor.back")
            Spacer()
            Button {
                Task {
                    guard await model.save() else { return }
                    saveCount += 1
                    dismiss()
                }
            } label: {
                Group {
                    if model.isSaving {
                        ProgressView()
                    } else {
                        Text("保存").font(.system(size: 15, weight: .bold))
                    }
                }
                .foregroundStyle(Theme.ink)
                .frame(width: 72, height: 38)
                .background(Theme.accent.opacity(model.hasUnsavedChanges ? 0.55 : 0.15), in: Capsule())
            }
            .disabled(!model.hasUnsavedChanges || model.isSaving)
            .accessibilityIdentifier("editor.save")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var photo: some View {
        switch model.state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed:
            ContentUnavailableView(
                "写真を開けませんでした", systemImage: "exclamationmark.triangle",
                description: Text("iCloudの写真は、通信できる場所で開いてください。")
            )
        case .ready:
            PreviewSurfaceView(surface: model.surface)
                .aspectRatio(model.aspectRatio, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(alignment: .bottom) { compareHint }
                .contentShape(Rectangle())
                .onLongPressGesture(minimumDuration: .infinity) {} onPressingChanged: { isPressing in
                    model.isComparing = isPressing
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 16)
                .accessibilityElement()
                .accessibilityLabel("編集中の写真")
                .accessibilityAction(named: "元の写真と切り替える") { model.isComparing.toggle() }
                .accessibilityIdentifier("editor.photo")
        }
    }

    private var compareHint: some View {
        Text(model.isComparing ? "元の写真" : "長押しで元の写真")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.black.opacity(0.35), in: Capsule())
            .padding(.bottom, 12)
            .opacity(model.look.isOriginal ? 0 : 1)
            .allowsHitTesting(false)
    }

    private var tools: some View {
        VStack(spacing: 8) {
            switch tool {
            case .filters: FilterControls(look: $model.look, thumbnails: model.thumbnails)
            case .effects: EffectControls(look: $model.look)
            case .presets: presetControls
            }
            HStack(spacing: 20) {
                toolButton("フィルター", .filters, identifier: "editor.filters")
                toolButton("エフェクト", .effects, identifier: "editor.effects")
                toolButton("プリセット", .presets, identifier: "editor.presets")
            }
        }
        .padding(.top, 14)
        .padding(.bottom, 4)
        .disabled(model.state != .ready)
    }

    /// 高さは、ほかの 2 つの操作部に揃える。
    private var presetControls: some View {
        VStack(spacing: 14) {
            PresetBar(look: $model.look, presets: model.presets, thumbnails: model.thumbnails) { notice = $0 }
            Text(verbatim: notice.map { "\($0.title)  \($0.caption)" } ?? "タップで呼び出し、＋で今の設定を登録")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 16)
        }
        .frame(height: 120)
        .onDisappear { notice = nil }
    }

    private func toolButton(_ title: LocalizedStringKey, _ target: Tool, identifier: String) -> some View {
        Button {
            tool = target
        } label: {
            VStack(spacing: 5) {
                Capsule()
                    .fill(tool == target ? Theme.accent : .clear)
                    .frame(width: 16, height: 3)
                Text(title)
                    .font(.system(size: 14, weight: tool == target ? .bold : .medium))
                    .foregroundStyle(tool == target ? Theme.ink : Theme.muted)
            }
            .frame(minWidth: 88, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(tool == target ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}
