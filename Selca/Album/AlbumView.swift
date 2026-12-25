import Photos
import PhotosUI
import SwiftUI

struct AlbumView: View {
    let library: PhotoLibrary
    let presets: Presets
    @Binding var tab: RootView.Tab

    @Environment(\.openURL) private var openURL
    @State private var opened: OpenedAsset?

    private struct OpenedAsset: Identifiable {
        let asset: PHAsset
        var id: String { asset.localIdentifier }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if library.canRead {
                grid
            } else if library.status == .notDetermined {
                Spacer()
            } else {
                permissionNotice
            }
        }
        .overlay(alignment: .bottom) {
            TabSwitcher(tab: $tab)
                .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
                .padding(.bottom, 8)
        }
        .task { await library.open() }
        .fullScreenCover(item: $opened) { opened in
            Group {
                if opened.asset.mediaType == .video {
                    VideoView(asset: opened.asset)
                } else {
                    EditorView(asset: opened.asset, presets: presets)
                }
            }
            .tint(Theme.accent)
            .preferredColorScheme(.light)
        }
    }

    private var header: some View {
        HStack {
            Menu {
                ForEach(library.albums) { album in
                    Button {
                        library.select(album)
                    } label: {
                        if album.id == library.selectedAlbumID {
                            Label(album.title, systemImage: "checkmark")
                        } else {
                            Text(verbatim: album.title)
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(verbatim: library.selectedAlbum?.title ?? "アルバム")
                        .font(.system(size: 20, weight: .bold))
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(Theme.ink)
                .frame(minHeight: 44)
            }
            .disabled(library.albums.count < 2)
            .accessibilityIdentifier("album.menu")
            Spacer()
            if library.status == .limited {
                Button("写真を追加", action: pickMorePhotos)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var grid: some View {
        if library.assets.count == 0 {
            ContentUnavailableView(
                "写真と動画がありません", systemImage: "photo.on.rectangle",
                description: Text("カメラで撮ると、ここに並びます。")
            )
        } else {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                    ForEach(0..<library.assets.count, id: \.self) { index in
                        let asset = library.assets.object(at: index)
                        Button {
                            opened = OpenedAsset(asset: asset)
                        } label: {
                            AssetThumbnail(asset: asset)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(label(for: asset))
                        .accessibilityIdentifier("album.\(asset.mediaType == .video ? "video" : "photo").\(index)")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 72)
            }
        }
    }

    private func label(for asset: PHAsset) -> Text {
        let kind = asset.mediaType == .video ? "動画" : "写真"
        guard let date = asset.creationDate else { return Text(verbatim: kind) }
        return Text("\(date, format: .dateTime.year().month().day())の\(kind)")
    }

    private var permissionNotice: some View {
        ContentUnavailableView {
            Label("写真を表示できません", systemImage: "photo.on.rectangle")
        } description: {
            Text("設定で写真へのアクセスを許可すると、撮った写真の編集と、動画の再生ができます。")
        } actions: {
            Button("設定を開く") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func pickMorePhotos() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let root = scenes.first?.keyWindow?.rootViewController else { return }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: root)
    }
}

private struct AssetThumbnail: View {
    let asset: PHAsset
    @State private var image: UIImage?

    var body: some View {
        Theme.surface
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if asset.mediaType == .video {
                    Text(verbatim: Int(asset.duration.rounded()).asPlaybackTime)
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 3)
                        .padding(8)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .task(id: asset.localIdentifier) {
                for await thumbnail in PhotoLoader.thumbnails(for: asset, side: 400) {
                    image = thumbnail
                }
            }
    }
}
