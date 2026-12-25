import CoreImage
import Observation
import SelcaEngine
import UIKit

/// フィルター一覧の見本。見本写真ではなく、いま写しているものや編集中の写真から作る。
@MainActor
@Observable
final class FilterThumbnails {
    nonisolated static let originalID = "original"

    private(set) var images: [String: UIImage] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?

    func update(from source: CIImage) {
        task?.cancel()
        task = Task {
            let rendered = await Self.render(source)
            if !Task.isCancelled { images = rendered }
        }
    }

    private nonisolated static func render(_ source: CIImage) async -> [String: UIImage] {
        await Task.detached(priority: .userInitiated) {
            let renderer = LookRenderer.shared
            // 縮小を 1 回で済ませ、各フィルターは小さい画像にだけかける。
            guard let small = renderer.cgImage(from: source.squareThumbnail(side: 210)) else { return [:] }
            let base = CIImage(cgImage: small)
            var images = [originalID: UIImage(cgImage: small)]
            for filter in PhotoFilter.all {
                let output = renderer.render(base, with: Look(filterID: filter.id))
                images[filter.id] = renderer.cgImage(from: output).map { UIImage(cgImage: $0) }
            }
            return images
        }.value
    }
}
