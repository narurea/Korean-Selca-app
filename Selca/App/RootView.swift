import SwiftUI

struct RootView: View {
    enum Tab {
        case album, camera
    }

    @State private var tab = Tab.camera
    @State private var camera = CameraModel()
    @State private var library = PhotoLibrary()

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            switch tab {
            case .camera: CameraView(model: camera, tab: $tab)
            case .album: AlbumView(library: library, tab: $tab)
            }
        }
    }
}

/// 画面下の「アルバム / カメラ」の切り替え。
struct TabSwitcher: View {
    @Binding var tab: RootView.Tab

    var body: some View {
        HStack(spacing: 0) {
            button("アルバム", .album, identifier: "tab.album")
            button("カメラ", .camera, identifier: "tab.camera")
        }
        .padding(4)
        .background(Theme.surface, in: Capsule())
    }

    private func button(_ title: LocalizedStringKey, _ target: RootView.Tab, identifier: String) -> some View {
        Button {
            tab = target
        } label: {
            Text(title)
                .font(.system(size: 14, weight: tab == target ? .bold : .medium))
                .foregroundStyle(tab == target ? Theme.ink : Theme.muted)
                .frame(width: 96, height: 36)
                .background(tab == target ? Color.white : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(tab == target ? .isSelected : [])
    }
}
