import SwiftUI
import MetalKit

struct ShaderView: NSViewRepresentable {
    let store: ShaderStore

    func makeNSView(context: Context) -> MTKView {
        let view = MTKView()
        if let renderer = ShaderRenderer(view: view) {
            context.coordinator.renderer = renderer
            store.renderer = renderer
            store.apply()
        }
        return view
    }

    func updateNSView(_ view: MTKView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// Keeps the renderer alive: the view only holds its delegate weakly.
    final class Coordinator { var renderer: ShaderRenderer? }
}
