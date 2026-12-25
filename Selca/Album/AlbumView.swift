import Photos
import PhotosUI
import SwiftUI

struct AlbumView: View {
    let library: PhotoLibrary
    let presets: Presets
    @Binding var tab: RootView.Tab

    @Environment(\.openURL) private var openURL
    @State private var editing: EditingPhoto?

    private struct EditingPhoto: Identifiable {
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
        .fullScreenCover(item: $editing) { photo in
            EditorView(asset: photo.asset, presets: presets)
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
                "写真がありません", systemImage: "photo.on.rectangle",
                description: Text("カメラで撮ると、ここに並びます。")
            )
        } else {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                    ForEach(0..<library.assets.count, id: \.self) { index in
                        let asset = library.assets.object(at: index)
                        Button {
                            editing = EditingPhoto(asset: asset)
                        } label: {
                            AssetThumbnail(asset: asset)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(asset.creationDate.map { Text("\($0, format: .dateTime.year().month().day())の写真") } ?? Text("写真"))
                        .accessibilityIdentifier("album.photo.\(index)")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 72)
            }
        }
    }

    private var permissionNotice: some View {
        ContentUnavailableView {
            Label("写真を表示できません", systemImage: "photo.on.rectangle")
        } description: {
            Text("設定で写真へのアクセスを許可すると、撮った写真を編集できます。")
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
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .task(id: asset.localIdentifier) {
                for await thumbnail in PhotoLoader.thumbnails(for: asset, side: 400) {
                    image = thumbnail
                }
            }
    }
}
