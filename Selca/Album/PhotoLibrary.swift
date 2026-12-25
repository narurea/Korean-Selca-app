import AVFoundation
import Observation
import Photos
import UIKit

struct Album: Identifiable, Equatable {
    let id: String
    let title: String
    let collection: PHAssetCollection
}

@MainActor
@Observable
final class PhotoLibrary: NSObject {
    private(set) var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    private(set) var albums: [Album] = []
    private(set) var assets = PHFetchResult<PHAsset>()
    private(set) var selectedAlbumID: String?

    @ObservationIgnored private var isObserving = false

    var canRead: Bool { status == .authorized || status == .limited }
    var selectedAlbum: Album? { albums.first { $0.id == selectedAlbumID } }

    func open() async {
        status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard canRead else { return }
        if !isObserving {
            PHPhotoLibrary.shared().register(self)
            isObserving = true
        }
        reload()
    }

    func select(_ album: Album) {
        selectedAlbumID = album.id
        loadAssets()
    }

    private func reload() {
        albums = Self.fetchAlbums()
        if selectedAlbum == nil {
            selectedAlbumID = albums.first?.id
        }
        loadAssets()
    }

    private func loadAssets() {
        guard let collection = selectedAlbum?.collection else {
            assets = PHFetchResult()
            return
        }
        assets = PHAsset.fetchAssets(in: collection, options: Self.mediaOptions())
    }

    private static func mediaOptions() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(
            format: "mediaType == %d OR mediaType == %d", PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue
        )
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        return options
    }

    /// 最近の項目を先頭に、写真か動画が 1 つ以上あるアルバムを並べる。
    private static func fetchAlbums() -> [Album] {
        var collections: [PHAssetCollection] = []
        for subtype in [PHAssetCollectionSubtype.smartAlbumUserLibrary, .smartAlbumSelfPortraits, .smartAlbumFavorites] {
            PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: subtype, options: nil)
                .enumerateObjects { collection, _, _ in collections.append(collection) }
        }
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
            .enumerateObjects { collection, _, _ in collections.append(collection) }

        return collections.compactMap { collection in
            let options = mediaOptions()
            options.fetchLimit = 1
            let isLibrary = collection.assetCollectionSubtype == .smartAlbumUserLibrary
            guard isLibrary || PHAsset.fetchAssets(in: collection, options: options).count > 0 else { return nil }
            return Album(id: collection.localIdentifier, title: title(of: collection), collection: collection)
        }
    }

    /// 標準のアルバムの名前は端末が日本語でも英語で返ることがあるので、こちらで付ける。
    private static func title(of collection: PHAssetCollection) -> String {
        switch collection.assetCollectionSubtype {
        case .smartAlbumUserLibrary: "最近の項目"
        case .smartAlbumSelfPortraits: "セルフィー"
        case .smartAlbumFavorites: "お気に入り"
        default: collection.localizedTitle ?? "アルバム"
        }
    }
}

extension PhotoLibrary: PHPhotoLibraryChangeObserver {
    nonisolated func photoLibraryDidChange(_ change: PHChange) {
        Task { @MainActor in self.reload() }
    }
}

enum PhotoLoader {
    /// 低画質の画像が先に届き、続けて本来の画質が届く。
    static func thumbnails(for asset: PHAsset, side: CGFloat) -> AsyncStream<UIImage> {
        AsyncStream { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true
            let id = PHImageManager.default().requestImage(
                for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFill, options: options
            ) { image, info in
                if let image { continuation.yield(image) }
                if info?[PHImageResultIsDegradedKey] as? Bool != true { continuation.finish() }
            }
            continuation.onTermination = { _ in PHImageManager.default().cancelImageRequest(id) }
        }
    }

    static func playerItem(for asset: PHAsset) async -> AVPlayerItem? {
        await withCheckedContinuation { continuation in
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { item, _ in
                continuation.resume(returning: item)
            }
        }
    }

    /// 編集用の元データ。iCloud にしかない写真はダウンロードする。
    static func originalData(for asset: PHAsset) async -> Data? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            options.version = .current
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                continuation.resume(returning: data)
            }
        }
    }
}
