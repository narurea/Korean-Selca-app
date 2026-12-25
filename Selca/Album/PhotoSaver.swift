import Foundation
import Photos

enum PhotoSaver {
    enum Failure: Error {
        case denied
    }

    static func requestAccess() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        return status == .authorized || status == .limited
    }

    static func save(_ data: Data) async throws {
        guard await requestAccess() else { throw Failure.denied }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
        }
    }

    /// 容量を二重に使わないよう、ファイルはコピーせずに移す。
    static func saveVideo(at url: URL) async throws {
        guard await requestAccess() else { throw Failure.denied }
        try await PHPhotoLibrary.shared().performChanges {
            let options = PHAssetResourceCreationOptions()
            options.shouldMoveFile = true
            PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: url, options: options)
        }
    }
}
