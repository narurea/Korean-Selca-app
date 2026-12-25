import CoreImage
import Observation
import SelcaEngine
import UIKit

/// フィルターとプリセットの見本。見本写真ではなく、いま写しているものや編集中の写真から作る。
@MainActor
@Observable
final class FilterThumbnails {
    nonisolated static let originalID = "original"

    private(set) var images: [Look: UIImage] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?

    func update(from source: CIImage, presets: PresetList) {
        task?.cancel()
        task = Task {
            let rendered = await Self.render(source, presets: presets.looks)
            if !Task.isCancelled { images = rendered }
        }
    }

    private nonisolated static func render(_ source: CIImage, presets: [Look]) async -> [Look: UIImage] {
        await Task.detached(priority: .userInitiated) {
            let renderer = LookRenderer.shared
            // 縮小を 1 回で済ませ、各フィルターは小さい画像にだけかける。
            guard let small = renderer.cgImage(from: source.squareThumbnail(side: 210)) else { return [:] }
            let base = CIImage(cgImage: small)
            var images = [Look.original: UIImage(cgImage: small)]
            for look in PhotoFilter.all.map({ Look(filterID: $0.id) }) + presets {
                images[look] = renderer.cgImage(from: renderer.render(base, with: look)).map { UIImage(cgImage: $0) }
            }
            return images
        }.value
    }
}
