import SwiftUI
import AppKit

struct ContentView: View {
    @State private var store = ShaderStore()
    @State private var permission: AudioPermission
    @State private var showSetup: Bool
    @AppStorage("showEditor") private var showEditor = true

    private static let setupDoneKey = "setupDone"

    init() {
        let p = AudioPermission()
        _permission = State(initialValue: p)
        _showSetup = State(initialValue: !UserDefaults.standard.bool(forKey: Self.setupDoneKey) || p.state != .granted)
    }

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                viewport
                if showEditor {
                    Divider()
                    EditorPanel(store: store)
                }
                Divider()
                SidePanel(store: store, permission: permission, showEditor: $showEditor) { showSetup = true }
            }
            if showSetup {
                SetupView(store: store, permission: permission) {
                    UserDefaults.standard.set(true, forKey: Self.setupDoneKey)
                    showSetup = false
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showSetup)
        .frame(minWidth: showEditor ? 1150 : 760, minHeight: 620)
        .onChange(of: permission.state) { _, state in
            if state == .granted { store.restartAudio() }
        }
        // Coming back from System Settings: look again.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            permission.refresh()
        }
    }

    /// The device: the shader, the player's controls over it, and the mouse as a finger.
    private var viewport: some View {
        ZStack {
            ShaderView(store: store)
            PlayerOverlay(model: store.player)
            TouchCatcher(model: store.player)
        }
        .aspectRatio(store.player.aspect, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 26))
        .overlay(alignment: .bottomLeading) {
            if let failure = store.failure {
                Text(failure.line > 0 ? "line \(failure.line): \(failure.message)" : failure.message)
                    .font(.system(.caption, design: .monospaced))
                    .padding(8)
                    .background(.red.opacity(0.85), in: RoundedRectangle(cornerRadius: 6))
                    .foregroundStyle(.white)
                    .padding(8)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.85))
    }
}
