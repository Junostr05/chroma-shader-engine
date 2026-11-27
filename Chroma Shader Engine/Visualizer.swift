import AppKit
import MetalKit

/// The shader alone on the whole screen: no player, no controls, no cursor. Escape brings it back.
/// The preview's own MTKView (with its renderer, sound and state) is moved into a borderless window and back.
@MainActor
final class Visualizer {
    private var window: VisualizerWindow?
    private weak var home: NSView?
    private weak var renderer: ShaderRenderer?
    private var previousOptions: NSApplication.PresentationOptions = []
    private var observer: Any?

    var isOn: Bool { window != nil }
    var onChange: ((Bool) -> Void)?

    func enter(view: MTKView, renderer: ShaderRenderer) {
        guard window == nil, let home = view.superview, let screen = view.window?.screen ?? NSScreen.main else { return }
        self.home = home
        self.renderer = renderer

        let w = VisualizerWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.isRestorable = false
        w.backgroundColor = .black
        w.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        w.onExit = { [weak self] in self?.exit() }
        let content = CursorHidingView(frame: NSRect(origin: .zero, size: screen.frame.size))
        w.contentView = content
        view.frame = content.bounds
        content.addSubview(view)
        renderer.fillsScreen = true

        previousOptions = NSApp.presentationOptions
        NSApp.presentationOptions = [.hideDock, .hideMenuBar]
        w.setFrame(screen.frame, display: true)
        w.makeKeyAndOrderFront(nil)
        w.makeFirstResponder(content)
        window = w
        NSCursor.setHiddenUntilMouseMoves(true)
        // A screen that goes away (a display unplugged) ends it.
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.exit() }
        }
        onChange?(true)
    }

    func exit() {
        guard let w = window else { return }
        window = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        if let view = w.contentView?.subviews.first as? MTKView, let home {
            view.frame = home.bounds
            home.addSubview(view)
        }
        renderer?.fillsScreen = false
        NSApp.presentationOptions = previousOptions
        w.orderOut(nil)
        NSCursor.setHiddenUntilMouseMoves(false)
        home?.window?.makeKeyAndOrderFront(nil)
        onChange?(false)
    }
}

private final class VisualizerWindow: NSWindow {
    var onExit: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    /// Escape (and ⌘.).
    override func cancelOperation(_ sender: Any?) { onExit?() }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onExit?() }          // other keys do nothing (and do not beep)
    }
    override func performClose(_ sender: Any?) { onExit?() }
}

/// Hides the pointer again a moment after the mouse rests.
private final class CursorHidingView: NSView {
    private var hide: DispatchWorkItem?
    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        hide?.cancel()
        let work = DispatchWorkItem { NSCursor.setHiddenUntilMouseMoves(true) }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }
}
