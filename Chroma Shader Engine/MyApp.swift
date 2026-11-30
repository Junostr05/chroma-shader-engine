import SwiftUI
import AppKit

@main struct MyApp: App {
    @State private var store = ShaderStore()
    /// One agent server for the whole app. A server per window left the old one listening whenever the window was closed
    /// and opened again, each on the next port, with mcp.json naming the newest.
    @State private var mcp = MCPService()

    init() { DetachedLaunch.begin() }

    var body: some Scene {
        WindowGroup {
            ContentView(store: store, mcp: mcp)
        }
        .defaultSize(width: 1280, height: 820)
        .commands { AppCommands(store: store) }

        // The preview and the code editor, taken out of the main window.
        // (WindowGroup with a value, not Window: those are not opened at launch, only when asked for.)
        WindowGroup("Preview", id: DetachedKind.preview.rawValue, for: String.self) { _ in
            DetachedWindowView(store: store, kind: .preview)
        }
        .defaultSize(width: 440, height: 800)

        WindowGroup("Code", id: DetachedKind.editor.rawValue, for: String.self) { _ in
            DetachedWindowView(store: store, kind: .editor)
        }
        .defaultSize(width: 640, height: 720)
    }
}

/// True for the first moments after launch, when macOS may bring back detached windows from the last session.
@MainActor enum DetachedLaunch {
    static var isStarting = true
    static func begin() {
        Task { try? await Task.sleep(for: .seconds(3)); isStarting = false }
    }
}

/// Keeps a detached window out of the state macOS restores at the next launch.
struct WindowSetup: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { v.window?.isRestorable = false }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

enum DetachedKind: String {
    case preview = "preview", editor = "editor"
    @MainActor var title: String { self == .preview ? tr("Preview", "Vorschau") : tr("Code", "Code") }
}

/// A pane in a window of its own: one button above it to put it back into the main window.
struct DetachedWindowView: View {
    let store: ShaderStore
    let kind: DetachedKind
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    flag(false)
                    dismissWindow(id: kind.rawValue)
                } label: {
                    Label(kind == .preview ? tr("Attach preview", "Vorschau wieder einfügen") : tr("Attach code", "Code wieder einfügen"), systemImage: "arrow.down.right.and.arrow.up.left")
                }
                Spacer()
                Text(store.selected?.name ?? "").font(.callout).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider()
            if kind == .preview {
                PreviewPane(store: store, onDetach: nil)
            } else {
                EditorPanel(store: store, onDetach: nil)
            }
        }
        .frame(minWidth: kind == .preview ? 280 : 360, minHeight: 360)
        .navigationTitle(kind.title)
        .background(WindowSetup())
        .onAppear {
            // macOS reopens the windows of the last session; the app always starts with everything attached.
            if DetachedLaunch.isStarting { dismissWindow(id: kind.rawValue); return }
            flag(true)
        }
        .onDisappear { flag(false) }          // closing the window puts the pane back, too
    }

    private func flag(_ on: Bool) {
        if kind == .preview { store.previewDetached = on } else { store.editorDetached = on }
    }
}
