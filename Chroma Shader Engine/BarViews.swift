import SwiftUI
import AppKit

/// The mouse on the tab bar preview: press, drag and release are a finger, scrolling scrolls the page behind.
struct BarCatcher: NSViewRepresentable {
    let scene: BarScene
    /// The mock screen's size in points.
    let screen: CGSize

    func makeNSView(context: Context) -> CatcherView {
        let v = CatcherView()
        v.scene = scene
        v.screen = screen
        return v
    }

    func updateNSView(_ view: CatcherView, context: Context) {
        view.scene = scene
        view.screen = screen
    }

    @MainActor
    final class CatcherView: NSView {
        var scene: BarScene?
        var screen = CGSize.zero

        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        private func point(_ event: NSEvent) -> CGPoint {
            let p = convert(event.locationInWindow, from: nil)
            guard bounds.width > 0, bounds.height > 0 else { return .zero }
            return CGPoint(x: p.x / bounds.width * screen.width, y: p.y / bounds.height * screen.height)
        }

        override func mouseDown(with event: NSEvent) { scene?.pointerDown(point(event), now: CACurrentMediaTime()) }
        override func mouseDragged(with event: NSEvent) { scene?.pointerDragged(point(event), now: CACurrentMediaTime()) }
        override func mouseUp(with event: NSEvent) { scene?.pointerUp(point(event), now: CACurrentMediaTime()) }

        override func scrollWheel(with event: NSEvent) {
            let k: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 12
            scene?.scroll(by: -event.scrollingDeltaY * k)
        }
    }
}

/// The inspector's section for a tab bar shader: what the bar shows and the states a shader has to cope with.
struct BarSection: View {
    let store: ShaderStore

    var body: some View {
        @Bindable var scene = store.barScene
        Section(tr("Tab bar", "Tab-Leiste")) {
            Toggle(tr("Contracted", "Zusammengezogen"), isOn: $scene.contractedTarget)
            Toggle(tr("Shrink when scrolling", "Beim Scrollen verkleinern"), isOn: $scene.shrinkOnScroll)
            Toggle(tr("Slid away", "Weggeschoben"), isOn: $scene.slidAway)
            LabeledContent(tr("Player opening", "Player öffnet")) {
                Slider(value: $scene.handOff, in: 0...1)
            }
            Toggle(tr("Reduce Motion", "Bewegung reduzieren"), isOn: $scene.reduceMotion)
            Text(tr("Click tabs and buttons in the preview, drag along the tabs for the press lens, scroll the page to contract the bar. The glass is imitated, and the contracted and landscape layouts are estimates.",
                    "In der Vorschau Tabs und Tasten anklicken, über die Tabs ziehen für die Linse, die Seite scrollen, um die Leiste zusammenzuziehen. Das Glas ist nachgeahmt, zusammengezogenes und Querformat-Layout sind geschätzt."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        Section(tr("Mini player", "Mini-Player")) {
            Toggle(tr("Shown", "Sichtbar"), isOn: $scene.capsuleShown)
            Toggle(tr("Progress line", "Fortschrittslinie"), isOn: $scene.progressShown)
            ForEach(BarButton.allCases) { button in
                Toggle(button.name, isOn: Binding(
                    get: { scene.buttons.contains(button) },
                    set: { if $0 { scene.buttons.insert(button) } else { scene.buttons.remove(button) } }))
            }
            .disabled(!scene.capsuleShown)
        }
        Section(tr("Layers", "Ebenen")) {
            ForEach(store.runningManifest?.layers ?? []) { layer in
                Toggle(layer.rawValue, isOn: Binding(
                    get: { !scene.hiddenLayers.contains(layer) },
                    set: { if $0 { scene.hiddenLayers.remove(layer) } else { scene.hiddenLayers.insert(layer) } }))
            }
        }
    }
}
