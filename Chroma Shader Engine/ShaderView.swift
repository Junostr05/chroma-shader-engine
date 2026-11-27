import SwiftUI
import MetalKit

struct ShaderView: NSViewRepresentable {
    let store: ShaderStore

    /// The MTKView sits in a container of its own, so the full screen visualizer can borrow it and put it back.
    func makeNSView(context: Context) -> NSView {
        let host = NSView()
        let view = MTKView(frame: host.bounds)
        view.autoresizingMask = [.width, .height]
        host.addSubview(view)
        if let renderer = ShaderRenderer(view: view) {
            context.coordinator.renderer = renderer
            store.renderer = renderer
            store.shaderView = view
            store.apply()
        }
        return host
    }

    func updateNSView(_ view: NSView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// Keeps the renderer alive: the view only holds its delegate weakly.
    final class Coordinator { var renderer: ShaderRenderer? }
}
