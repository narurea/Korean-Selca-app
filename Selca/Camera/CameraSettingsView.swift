import SelcaEngine
import SwiftUI

/// 写真と動画の画質の設定。いまのカメラで使えないものは、薄くして選べなくする。
struct CameraSettingsView: View {
    let model: CameraModel

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(spacing: 14) {
                    videoSection
                    photoSection
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(Theme.ink)
        .presentationDetents([.height(548), .large])
        .presentationBackground(Theme.background)
    }

    private var header: some View {
        HStack {
            Text("画質の設定").font(.system(size: 18, weight: .bold))
            Spacer()
            Button("完了") { dismiss() }
                .font(.system(size: 16, weight: .semibold))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings.done")
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 4)
    }

    // MARK: - 動画

    private var videoSection: some View {
        section("動画", systemImage: "video") {
            OptionRow(
                title: "画質",
                options: VideoQuality.allCases,
                selected: model.videoFormat.quality,
                isEnabled: { model.support.supports($0) },
                label: \.label,
                identifier: { "settings.video.\($0.rawValue)" },
                select: { model.setVideoQuality($0) }
            )
            OptionRow(
                title: "1秒あたりのコマ数(fps)",
                options: FrameRate.allCases,
                selected: model.videoFormat.frameRate,
                isEnabled: { model.support.supports(VideoFormat(quality: model.videoFormat.quality, frameRate: $0)) },
                label: { "\($0.rawValue)" },
                identifier: { "settings.fps.\($0.rawValue)" },
                select: { model.setFrameRate($0) }
            )
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: videoSummary)
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .accessibilityIdentifier("settings.video.summary")
                Text(verbatim: videoNote).font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
        }
    }

    private var videoSummary: String {
        let format = model.videoFormat
        let size = format.quality.size(for: model.aspect)
        return "\(size.width) × \(size.height)・\(format.frameRate.rawValue)fps・1分で約\(format.megabytesPerMinute(for: model.aspect))MB"
    }

    private var videoNote: String {
        let format = model.videoFormat
        let feel = switch format.frameRate {
        case .fps24: "24fpsは映画のような雰囲気になります。"
        case .fps30: "30fpsは標準的ななめらかさです。"
        case .fps60: "60fpsは動きがなめらかで、暗い場所では少し暗く写ります。"
        }
        return format.quality == .uhd ? feel + "4Kは容量と電池を多く使います。" : feel
    }

    // MARK: - 写真

    private var photoSection: some View {
        section("静音で撮る写真", systemImage: "camera") {
            OptionRow(
                title: "画質",
                options: SilentPhotoQuality.allCases,
                selected: model.support.hasHighSilentPhoto ? model.silentPhotoQuality : .standard,
                isEnabled: { $0 == .standard || model.support.hasHighSilentPhoto },
                label: \.label,
                identifier: { "settings.photo.\($0.rawValue)" },
                select: { model.silentPhotoQuality = $0 }
            )
            VStack(alignment: .leading, spacing: 4) {
                if let photoSummary {
                    Text(verbatim: photoSummary)
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .accessibilityIdentifier("settings.photo.summary")
                }
                Text("静音を切った写真は、この設定に関係なく最大約1200万画素で撮ります。")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private var photoSummary: String? {
        model.support.silentPhotoSize(model.silentPhotoQuality, aspect: model.aspect).map {
            let pixels = (Double($0.width * $0.height) / 10_000)
                .formatted(.number.precision(.significantDigits(1...2)).grouping(.never))
            return "\($0.width) × \($0.height)・約\(pixels)万画素"
        }
    }

    private func section(
        _ title: LocalizedStringKey, systemImage: String, @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: systemImage).font(.system(size: 15, weight: .bold))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.white, in: RoundedRectangle(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.surface, lineWidth: 1) }
    }
}

/// 見出しと、横に並べた選択肢。
private struct OptionRow<Option: Hashable>: View {
    let title: LocalizedStringKey
    let options: [Option]
    let selected: Option
    let isEnabled: (Option) -> Bool
    let label: (Option) -> String
    let identifier: (Option) -> String
    let select: (Option) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.muted)
            HStack(spacing: 0) {
                ForEach(options, id: \.self) { option in
                    let isSelected = option == selected
                    let isAvailable = isEnabled(option)
                    Button { select(option) } label: {
                        Text(verbatim: label(option))
                            .font(.system(size: 15, weight: isSelected ? .bold : .medium))
                            .foregroundStyle(isSelected ? Theme.ink : Theme.muted)
                            .opacity(isAvailable ? 1 : 0.35)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(isSelected ? Color.white : .clear, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!isAvailable)
                    .accessibilityHint(isAvailable ? "" : "いまのカメラと画質では使えません")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier(identifier(option))
                }
            }
            .padding(4)
            .background(Theme.surface, in: Capsule())
        }
        .accessibilityElement(children: .contain)
        .sensoryFeedback(.selection, trigger: selected)
    }
}
