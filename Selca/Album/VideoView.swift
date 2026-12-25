import AVKit
import Photos
import SwiftUI

/// アルバムの動画の再生。
struct VideoView: View {
    let asset: PHAsset

    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var hasFailed = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 19, weight: .medium))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.ink)
                .accessibilityLabel("戻る")
                .accessibilityIdentifier("video.back")
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding([.horizontal, .bottom], 16)
        }
        .background(Theme.background.ignoresSafeArea())
        .task { await open() }
        .onDisappear(perform: close)
    }

    @ViewBuilder
    private var content: some View {
        if let player {
            VideoPlayer(player: player)
                .aspectRatio(aspectRatio, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .accessibilityIdentifier("video.player")
        } else if hasFailed {
            ContentUnavailableView(
                "動画を開けませんでした", systemImage: "exclamationmark.triangle",
                description: Text("iCloudの動画は、通信できる場所で開いてください。")
            )
        } else {
            ProgressView()
        }
    }

    private var aspectRatio: CGFloat {
        CGFloat(max(asset.pixelWidth, 1)) / CGFloat(max(asset.pixelHeight, 1))
    }

    private func open() async {
        guard player == nil else { return }
        guard let item = await PhotoLoader.playerItem(for: asset) else {
            hasFailed = true
            return
        }
        guard !Task.isCancelled else { return }
        // 消音スイッチが入っていても、動画の音は鳴らす。
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        let player = AVPlayer(playerItem: item)
        self.player = player
        player.play()
    }

    private func close() {
        player?.pause()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
