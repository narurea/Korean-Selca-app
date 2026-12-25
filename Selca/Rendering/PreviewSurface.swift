import CoreImage
import MetalKit
import SwiftUI

/// Core Image の画像を Metal で画面に出す。カメラと編集画面で共用する。
@MainActor
final class PreviewSurface: NSObject {
    private let device = MTLCreateSystemDefaultDevice()
    private lazy var commandQueue = device?.makeCommandQueue()
    private let renderer = LookRenderer.shared
    private weak var view: MTKView?
    private var image: CIImage?

    func show(_ image: CIImage) {
        self.image = image
        view?.setNeedsDisplay()
    }

    fileprivate func makeView() -> MTKView {
        let view = MTKView(frame: .zero, device: device)
        view.delegate = self
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.framebufferOnly = false
        view.colorPixelFormat = .bgra8Unorm
        view.isOpaque = false
        view.backgroundColor = .clear
        (view.layer as? CAMetalLayer)?.colorspace = renderer.colorSpace
        self.view = view
        return view
    }
}

extension PreviewSurface: MTKViewDelegate {
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        view.setNeedsDisplay()
    }

    func draw(in view: MTKView) {
        guard let image, !image.extent.isEmpty, view.drawableSize.width > 0,
              let drawable = view.currentDrawable,
              let buffer = commandQueue?.makeCommandBuffer()
        else { return }

        let size = view.drawableSize
        let bounds = CGRect(origin: .zero, size: size)
        let origin = image.movedToOrigin
        let scale = min(size.width / origin.extent.width, size.height / origin.extent.height)
        let fitted = origin
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .transformed(by: CGAffineTransform(
                translationX: (size.width - origin.extent.width * scale) / 2,
                y: (size.height - origin.extent.height * scale) / 2
            ))

        let destination = CIRenderDestination(
            width: Int(size.width),
            height: Int(size.height),
            pixelFormat: view.colorPixelFormat,
            commandBuffer: buffer,
            mtlTextureProvider: { drawable.texture }
        )
        destination.colorSpace = renderer.colorSpace
        do {
            _ = try renderer.context.startTask(toClear: destination)
            _ = try renderer.context.startTask(toRender: fitted, from: bounds, to: destination, at: .zero)
        } catch {
            return
        }
        buffer.present(drawable)
        buffer.commit()
    }
}

struct PreviewSurfaceView: UIViewRepresentable {
    let surface: PreviewSurface

    func makeUIView(context: Context) -> MTKView { surface.makeView() }
    func updateUIView(_ view: MTKView, context: Context) {}
}
