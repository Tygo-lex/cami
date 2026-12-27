import CoreImage
import MetalKit
import SwiftUI

/// Houdt alleen het nieuwste beeld vast, tussen videoqueue en hoofdthread.
final class FrameStore: @unchecked Sendable {
    private let lock = NSLock()
    private var latest: CIImage?

    var image: CIImage? {
        get { lock.withLock { latest } }
        set { lock.withLock { latest = newValue } }
    }
}

struct Viewfinder: UIViewRepresentable {
    let frames: FrameStore
    let recipe: EditRecipe
    /// Live beeld tekent doorlopend, een foto alleen na een wijziging.
    var isLive = true
    /// Zo vaak per seconde wisselt de korrel.
    var grainRate = 12.0

    func makeCoordinator() -> Renderer { Renderer(frames: frames) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: context.coordinator.device)
        view.framebufferOnly = false
        (view.layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.displayP3)
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 30
        view.isOpaque = true
        view.isPaused = !isLive
        view.enableSetNeedsDisplay = !isLive
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.recipe = recipe
        context.coordinator.grainRate = grainRate
        if !isLive { view.setNeedsDisplay() }
    }

    final class Renderer: NSObject, MTKViewDelegate {
        let device = MTLCreateSystemDefaultDevice()
        var recipe = EditRecipe()
        var grainRate = 12.0
        private let frames: FrameStore
        private let commands: MTLCommandQueue?
        private let context: CIContext?
        private let colorSpace = CGColorSpace(name: CGColorSpace.displayP3)!

        init(frames: FrameStore) {
            self.frames = frames
            commands = device?.makeCommandQueue()
            context = commands.map { CIContext(mtlCommandQueue: $0, options: [.cacheIntermediates: false]) }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            if view.isPaused { view.setNeedsDisplay() }
        }

        func draw(in view: MTKView) {
            let size = view.drawableSize
            guard let source = frames.image, size.width > 0, size.height > 0,
                  let context, let buffer = commands?.makeCommandBuffer(),
                  let drawable = view.currentDrawable else { return }

            // Live leeft de korrel, zoals op film. Bij minder beweging staat hij stil.
            let moves = !view.isPaused && !UIAccessibility.isReduceMotionEnabled
            let edited = recipe.apply(to: source, seed: moves ? Int(CACurrentMediaTime() * grainRate) % 4096 : 0)
            let extent = edited.extent
            let scale = max(size.width / extent.width, size.height / extent.height)
            let target = CGRect(origin: .zero, size: size)
            let fitted = edited
                .transformed(by: .init(translationX: -extent.midX, y: -extent.midY))
                .transformed(by: .init(scaleX: scale, y: scale))
                .transformed(by: .init(translationX: size.width / 2, y: size.height / 2))
                .cropped(to: target)

            let destination = CIRenderDestination(width: Int(size.width), height: Int(size.height),
                                                  pixelFormat: view.colorPixelFormat, commandBuffer: buffer,
                                                  mtlTextureProvider: { drawable.texture })
            destination.colorSpace = colorSpace
            _ = try? context.startTask(toRender: fitted, to: destination)
            buffer.present(drawable)
            buffer.commit()
        }
    }
}
