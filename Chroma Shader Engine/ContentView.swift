import SwiftUI
import AppKit

/// The window: the shaders on the left, the device preview with the editor in the middle, the details on the right.
struct ContentView: View {
    @State private var store = ShaderStore()
    @State private var permission: AudioPermission
    @State private var showSetup: Bool
    @AppStorage("showEditor") private var showEditor = true
    @AppStorage("showInspector") private var showInspector = true

    static let setupDoneKey = "setupDone"

    init() {
        let p = AudioPermission()
        _permission = State(initialValue: p)
        _showSetup = State(initialValue: !UserDefaults.standard.bool(forKey: Self.setupDoneKey) || p.state != .granted
                           || ProcessInfo.processInfo.environment["CHROMA_SHOW_SETUP"] != nil)
    }

    var body: some View {
        NavigationSplitView {
            SidebarView(store: store)
                .navigationSplitViewColumnWidth(min: 170, ideal: 200, max: 260)
        } detail: {
            HSplitView {
                PreviewPane(store: store)
                    .frame(minWidth: 320)
                if showEditor {
                    EditorPanel(store: store)
                        .frame(minWidth: 300, idealWidth: 420)
                }
            }
            .inspector(isPresented: $showInspector) {
                InspectorView(store: store, permission: permission) { showSetup = true }
                    .inspectorColumnWidth(min: 250, ideal: 280, max: 360)
            }
        }
        .navigationTitle(store.selected?.name ?? "Chroma Shader Engine")
        .navigationSubtitle(store.nowPlayingTitle)
        .toolbar {
            ToolbarItem(placement: .status) {
                Button { showSetup = true } label: {
                    AudioStatusLabel(status: store.audioStatus, permission: permission)
                        .fixedSize()                       // the toolbar's glass takes its size from this
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.plain)
                .help("Audio-Einstellungen öffnen")
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button { store.save() } label: { Label("Sichern", systemImage: "square.and.arrow.down") }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!store.dirty)
                    .help("Shader sichern (⌘S)")
                Toggle(isOn: $showEditor) { Label("Editor", systemImage: "curlybraces") }
                    .toggleStyle(.button)
                    .help("Editor ein- oder ausblenden")
                Toggle(isOn: $showInspector) { Label("Informationen", systemImage: "sidebar.trailing") }
                    .toggleStyle(.button)
                    .help("Informationen ein- oder ausblenden")
            }
        }
        .sheet(isPresented: $showSetup) {
            SetupView(store: store, permission: permission) {
                UserDefaults.standard.set(true, forKey: Self.setupDoneKey)
                showSetup = false
            }
        }
        .frame(minWidth: 1080, minHeight: 640)
        .onChange(of: permission.state) { _, state in
            if state == .granted { store.restartAudio() }
        }
        // Coming back from System Settings: look again.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            permission.refresh()
        }
    }
}

/// The device the shader draws, on a neutral background.
struct PreviewPane: View {
    let store: ShaderStore

    var body: some View {
        ZStack {
            Rectangle().fill(Color(nsColor: .underPageBackgroundColor))
            device
                .padding(28)
        }
    }

    private var device: some View {
        let shape = RoundedRectangle(cornerRadius: 36, style: .continuous)
        return ZStack {
            ShaderView(store: store)
            PlayerOverlay(model: store.player)
            TouchCatcher(model: store.player)
        }
        .aspectRatio(store.player.aspect, contentMode: .fit)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 20, y: 10)
        .overlay(alignment: .bottom) {
            if let failure = store.failure {
                Label(failure.line > 0 ? "Zeile \(failure.line): \(failure.message)" : failure.message,
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .symbolRenderingMode(.multicolor)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .padding(14)
                    .frame(maxWidth: 360)
            }
        }
    }
}
