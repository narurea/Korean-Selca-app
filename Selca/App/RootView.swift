import SwiftUI

struct RootView: View {
    enum Tab {
        case album, photo, video
    }

    @State private var tab = Tab.photo
    @State private var camera = CameraModel()
    @State private var library = PhotoLibrary()

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            switch tab {
            case .photo, .video: CameraView(model: camera, tab: $tab)
            case .album: AlbumView(library: library, presets: camera.presets, tab: $tab)
            }
        }
    }
}

/// 画面下の「アルバム / 写真 / 動画」の切り替え。
struct TabSwitcher: View {
    @Binding var tab: RootView.Tab
    @Environment(\.labelTilt) private var tilt

    var body: some View {
        HStack(spacing: 0) {
            button("アルバム", .album, identifier: "tab.album")
            button("写真", .photo, identifier: "tab.photo")
            button("動画", .video, identifier: "tab.video")
        }
        .padding(4)
        .background(Theme.surface, in: Capsule())
        // 横持ちで縦に膨らんでも、まわりのボタンを動かさない。
        .frame(height: 44)
        .animation(.easeInOut(duration: 0.25), value: tilt)
    }

    private func button(_ title: LocalizedStringKey, _ target: RootView.Tab, identifier: String) -> some View {
        Button {
            tab = target
        } label: {
            Text(title)
                .font(.system(size: 14, weight: tab == target ? .bold : .medium))
                .foregroundStyle(tab == target ? Theme.ink : Theme.muted)
                .fixedSize()
                .turnsWithDevice()
                .frame(width: tilt.isSideways ? 64 : 84, height: tilt.isSideways ? 68 : 36)
                .background(tab == target ? Color.white : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(tab == target ? .isSelected : [])
    }
}
