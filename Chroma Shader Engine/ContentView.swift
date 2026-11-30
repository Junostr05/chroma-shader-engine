import SwiftUI
import AppKit

/// The window: the shaders on the left, the device preview with the editor in the middle, the details on the right.
struct ContentView: View {
    let store: ShaderStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var permission: AudioPermission
    @State private var showSetup: Bool
    @State private var showSettings = false
    @State private var settingsTab = 0
    let mcp: MCPService
    @AppStorage("showEditor") private var showEditor = true
    @AppStorage("showInspector") private var showInspector = true

    static let setupDoneKey = "setupDone"

    init(store: ShaderStore, mcp: MCPService) {
        self.store = store
        self.mcp = mcp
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
            // The inspector is an ordinary column: the system's floating .inspector panel slid over the right part of the
            // editor and hid its end of line and its scroll bar.
            HStack(spacing: 0) {
                if store.previewDetached && (store.editorDetached || !showEditor) {
                    VStack(spacing: 10) {
                        Image(systemName: "rectangle.on.rectangle").font(.largeTitle).foregroundStyle(.secondary)
                        Text(tr("Preview and code are in their own windows.", "Vorschau und Code sind in eigenen Fenstern.")).foregroundStyle(.secondary)
                        Text(tr("The buttons in the toolbar bring them back.", "Mit den Knöpfen oben in der Leiste kommen sie zurück.")).font(.caption).foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    HSplitView {
                        if !store.previewDetached {
                            PreviewPane(store: store, onDetach: { detach(.preview) })
                                .frame(minWidth: 280)
                        }
                        if showEditor && !store.editorDetached {
                            EditorPanel(store: store, onDetach: { detach(.editor) })
                                .frame(minWidth: 280, idealWidth: 420)
                        }
                    }
                }
                if showInspector {
                    Divider()
                    InspectorView(store: store, permission: permission) { showSetup = true }
                        .frame(minWidth: 260, idealWidth: 290, maxWidth: 340)
                        .fixedSize(horizontal: true, vertical: false)
                        .background(Color(nsColor: .windowBackgroundColor))
                }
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
                .help(tr("Open audio settings", "Audio-Einstellungen öffnen"))
            }
            // Their own toolbar group, apart from the audio indicator: each button shows what flows back into the window.
            ToolbarItemGroup(placement: .navigation) {
                if store.previewDetached {
                    Button { attach(.preview) } label: {
                        Label(tr("Attach preview", "Vorschau einfügen"), systemImage: "arrow.down.right.and.arrow.up.left")
                            .labelStyle(.titleAndIcon)
                    }
                    .help(tr("Bring the preview back into the main window", "Die Vorschau wieder ins Hauptfenster holen"))
                }
                if store.editorDetached {
                    Button { attach(.editor) } label: {
                        Label(tr("Attach code", "Code einfügen"), systemImage: "arrow.down.right.and.arrow.up.left")
                            .labelStyle(.titleAndIcon)
                    }
                    .help(tr("Bring the code back into the main window", "Den Code wieder ins Hauptfenster holen"))
                }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button { settingsTab = 1; showSettings = true } label: { Label(tr("Agents", "Agenten"), systemImage: "point.3.connected.trianglepath.dotted") }
                    .help(tr("Connect Claude or Codex", "Claude oder Codex verbinden"))
                Button { settingsTab = 0; showSettings = true } label: { Label(tr("Settings", "Einstellungen"), systemImage: "gearshape") }
                    .help(tr("Settings (⌘,)", "Einstellungen (⌘,)"))
                Button { store.save() } label: { Label(tr("Save", "Sichern"), systemImage: "square.and.arrow.down") }
                    .disabled(!store.dirty)
                    .help(tr("Save shader (⌘S)", "Shader sichern (⌘S)"))
                Toggle(isOn: $showEditor) { Label(tr("Editor", "Editor"), systemImage: "curlybraces") }
                    .toggleStyle(.button)
                    .help(tr("Show or hide the editor", "Editor ein- oder ausblenden"))
                Toggle(isOn: $showInspector) { Label(tr("Inspector", "Informationen"), systemImage: "sidebar.trailing") }
                    .toggleStyle(.button)
                    .help(tr("Show or hide the inspector", "Informationen ein- oder ausblenden"))
            }
        }
        .onAppear {
            mcp.store = store
            if UserDefaults.standard.bool(forKey: MCPService.enabledKey) { mcp.start() }
            if ProcessInfo.processInfo.environment["CHROMA_ANALYSIS_TEST"] != nil { store.runAnalysisSelfTest() }
        }
        .onChange(of: store.settingsRequest) { _, tab in
            if let tab { settingsTab = tab; showSettings = true; store.settingsRequest = nil }
        }
        .sheet(isPresented: $showSettings) { SettingsView(store: store, mcp: mcp, tab: $settingsTab) { showSettings = false } }
        .sheet(isPresented: $showSetup) {
            SetupView(store: store, permission: permission) {
                UserDefaults.standard.set(true, forKey: Self.setupDoneKey)
                showSetup = false
            }
        }
        .frame(minWidth: 940, minHeight: 600)
        .onChange(of: permission.state) { _, state in
            if state == .granted { store.restartAudio() }
        }
        // Coming back from System Settings: look again.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            permission.refresh()
        }
    }
}

extension ContentView {
    fileprivate func detach(_ kind: DetachedKind) {
        if kind == .preview { store.previewDetached = true } else { store.editorDetached = true }
        openWindow(id: kind.rawValue, value: kind.rawValue)
    }

    fileprivate func attach(_ kind: DetachedKind) {
        if kind == .preview { store.previewDetached = false } else { store.editorDetached = false }
        dismissWindow(id: kind.rawValue)
    }
}

/// The device the shader draws, on a neutral background.
struct PreviewPane: View {
    let store: ShaderStore
    var onDetach: (() -> Void)?

    var body: some View {
        ZStack {
            Rectangle().fill(Color(nsColor: .underPageBackgroundColor))
            device
                .padding(EdgeInsets(top: 28, leading: 28, bottom: 46, trailing: 28))
        }
        .overlay(alignment: .bottom) {
            HStack(spacing: 8) {
                StatusPill(store: store)
                if store.audioSource == .testSignal { TestSignalPill(store: store) }
            }
            .padding(.bottom, 12)
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 8) {
                Button { store.toggleRecording() } label: {
                    Image(systemName: store.isRecording ? "stop.fill" : "record.circle")
                        .foregroundStyle(.red)
                }
                .glassButtonStyle()
                .buttonBorderShape(.circle)
                .help(store.isRecording ? tr("Stop recording", "Aufnahme beenden") : tr("Record the preview with its sound (right-click for resolution and format)", "Die Vorschau mit Ton aufnehmen (Rechtsklick für Auflösung und Format)"))
                .contextMenu { RecordSettingsPickers().disabled(store.isRecording) }
                if store.kind == .player {
                    Button { store.toggleVisualizer() } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                        .glassButtonStyle()
                        .buttonBorderShape(.circle)
                        .help(tr("Full screen visualizer (⇧⌘F, Escape to leave)", "Vollbild-Visualizer (⇧⌘F, Escape zum Verlassen)"))
                }
                if let onDetach {
                    Button(action: onDetach) { Image(systemName: "arrow.up.forward.app") }
                        .glassButtonStyle()
                        .buttonBorderShape(.circle)
                        .help(tr("Detach the preview into its own window", "Vorschau in ein eigenes Fenster lösen"))
                }
            }
            .padding(10)
        }
        .overlay(alignment: .top) {
            if store.isRecording { RecordingPill(start: store.recordingStart, silent: store.recordingSilent).padding(.top, 14) }
        }
    }

    /// A tab bar is a phone's: with an iPad chosen the first iPhone stands in.
    private var barScreen: CGSize {
        let profile = store.player.profile.isTablet ? DeviceProfile.all[0] : store.player.profile
        return profile.size(landscape: store.player.landscape)
    }

    private var device: some View {
        let shape = RoundedRectangle(cornerRadius: 36, style: .continuous)
        return ZStack {
            ShaderView(store: store)
            if store.kind == .bar {
                BarCatcher(scene: store.barScene, screen: barScreen)
            } else {
                PlayerOverlay(model: store.player)
                TouchCatcher(model: store.player)
            }
        }
        .overlay {
            if store.showCostMap, let map = store.costMap { CostMapOverlay(map: map) }
        }
        .aspectRatio(store.kind == .bar ? barScreen.width / barScreen.height : store.player.aspect, contentMode: .fit)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 20, y: 10)
        .overlay(alignment: .bottom) {
            if let failure = store.failure {
                Label(failure.line > 0 ? tr("Line \(failure.line): \(failure.message)", "Zeile \(failure.line): \(failure.message)") : failure.message,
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

/// The state of the open shader at a glance, under the device: runs or not, frame rate and GPU time.
struct StatusPill: View {
    let store: ShaderStore

    private var colour: Color {
        if store.failure != nil { return .red }
        switch store.health {
        case .ok: return .green
        case .slowed: return .orange
        case .stopped: return .red
        }
    }

    private var text: String {
        if let f = store.failure { return f.line > 0 ? tr("Error in line \(f.line)", "Fehler in Zeile \(f.line)") : tr("Error", "Fehler") }
        if case .stopped = store.health { return tr("Stopped", "Angehalten") }
        let p = store.perf
        return String(format: "%.0f fps · %.1f ms GPU", p.fps, p.fullClockMs ?? p.liveMs)
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(colour).frame(width: 7, height: 7)
            Text(text).font(.caption.monospacedDigit())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .glassCapsule()
        .help(tr("Frame rate and GPU time per frame; details in the Analysis tab", "Frame-Rate und GPU-Zeit pro Bild; Details im Reiter „Analyse“"))
    }
}

/// Shown while the shaders hear the test signal: recordings are silent then. A click goes back to the system audio.
struct TestSignalPill: View {
    let store: ShaderStore

    var body: some View {
        Button { store.audioSource = .system } label: {
            HStack(spacing: 6) {
                Image(systemName: "speaker.slash.fill")
                Text(tr("Test signal, no sound in recordings", "Testsignal, Aufnahmen ohne Ton"))
            }
            .font(.caption)
            .foregroundStyle(.orange)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .glassCapsule()
        }
        .buttonStyle(.plain)
        .disabled(store.isRecording)
        .help(tr("Click to use the system audio again", "Klicken, um wieder den Systemton zu nehmen"))
    }
}

/// "● 00:12" while the preview is being recorded.
struct RecordingPill: View {
    let start: Date
    var silent = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let seconds = max(Int(context.date.timeIntervalSince(start)), 0)
            HStack(spacing: 6) {
                Circle().fill(.red).frame(width: 8, height: 8)
                Text(String(format: "%02d:%02d", seconds / 60, seconds % 60)).font(.caption.monospacedDigit())
                if silent { Text(tr("no sound", "ohne Ton")).font(.caption).foregroundStyle(.orange) }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .glassCapsule()
        }
    }
}

/// The choice of the recording's size and format, for menus.
struct RecordSettingsPickers: View {
    @AppStorage(RecordResolution.key) private var resolution = RecordResolution.p1080.rawValue
    @AppStorage(RecordCodec.key) private var codec = RecordCodec.standard.rawValue

    var body: some View {
        Picker(tr("Recording Resolution", "Aufnahmeauflösung"), selection: $resolution) {
            ForEach(RecordResolution.allCases) { Text($0.name).tag($0.rawValue) }
        }
        Picker(tr("Video Format", "Videoformat"), selection: $codec) {
            ForEach(RecordCodec.allCases) { Text($0.name).tag($0.rawValue) }
        }
    }
}
