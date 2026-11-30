import SwiftUI
import AppKit
import Metal

/// Information, the agent connection and the Chroma documentation agents get.
struct SettingsView: View {
    let store: ShaderStore
    let mcp: MCPService
    @Binding var tab: Int
    var close: () -> Void

    private static var sections: [(title: String, icon: String)] {
        [(tr("General", "Allgemein"), "gearshape"), (tr("Agents", "Agenten"), "point.3.connected.trianglepath.dotted"),
         (tr("Documentation", "Dokumentation"), "doc.text"), (tr("My Preferences", "Meine Vorlieben"), "heart.text.square")]
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                List(selection: Binding(get: { tab }, set: { tab = $0 ?? 0 })) {
                    ForEach(Self.sections.indices, id: \.self) { i in
                        Label(Self.sections[i].title, systemImage: Self.sections[i].icon).tag(i)
                    }
                }
                .listStyle(.sidebar)
                .frame(width: 190)
                Divider()
                VStack(alignment: .leading, spacing: 0) {
                    Text(Self.sections[tab].title)
                        .font(.title2.bold())
                        .padding([.top, .horizontal], 20)
                        .padding(.bottom, 4)
                    Group {
                        switch tab {
                        case 1: ScrollView { AgentsView(store: store, mcp: mcp) }
                        case 2: DocsPane()
                        case 3: PreferencesPane()
                        default: InfoPane(store: store, mcp: mcp)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider()
            HStack { Spacer(); Button(tr("Done", "Fertig"), action: close).keyboardShortcut(.defaultAction) }.padding(12)
        }
        .frame(width: 780, height: 580)
    }
}

private struct InfoPane: View {
    @AppStorage(RecordResolution.key) private var recordResolution = RecordResolution.p1080.rawValue
    @AppStorage(RecordCodec.key) private var recordCodec = RecordCodec.standard.rawValue
    let store: ShaderStore
    let mcp: MCPService
    @State private var converterTick = 0

    private var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] as? String ?? "?") (\(i?["CFBundleVersion"] as? String ?? "?"))"
    }

    var body: some View {
        Form {
            Section(tr("Language", "Sprache")) {
                @Bindable var lang = Lang.shared
                Picker(tr("Language", "Sprache"), selection: Binding(get: { lang.code }, set: { Lang.shared.choose($0) })) {
                    Text("English").tag("en")
                    Text("Deutsch").tag("de")
                }
                .pickerStyle(.segmented)
            }
            Section {
                Picker(tr("Resolution", "Auflösung"), selection: $recordResolution) {
                    ForEach(RecordResolution.allCases) { Text($0.name).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Picker(tr("Video format", "Videoformat"), selection: $recordCodec) {
                    ForEach(RecordCodec.allCases) { Text($0.name).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
            } header: {
                Text(tr("Recording", "Aufnahme"))
            } footer: {
                Text(tr("The pixels on the video's shorter side. The shader draws at this size while recording, so a heavy shader may record with fewer frames at 1440p. Higher sizes make larger files. H.265 files are smaller; H.264 plays everywhere.",
                        "Die Pixel auf der kürzeren Seite des Videos. Der Shader zeichnet beim Aufnehmen in dieser Größe, ein aufwendiger Shader schafft bei 1440p also eventuell weniger Bilder. Größere Auflösungen ergeben größere Dateien. H.265-Dateien sind kleiner, H.264 läuft überall."))
            }
            Section {
                ForEach(ShaderConverter.allCases) { converter in
                    ConverterRow(converter: converter, selected: ShaderConverter.current == converter) {
                        UserDefaults.standard.set(converter.rawValue, forKey: ShaderConverter.key)
                        converterTick += 1
                    }
                }
            } header: {
                Text(tr("WGSL → MSL converter", "WGSL → MSL-Übersetzer"))
            } footer: {
                Text(tr("The layer that turns a shader's WGSL into Metal. naga is the default. Tint is listed but not built in yet; the rest can be chosen. The choice applies the next time a shader is compiled.",
                        "Die Schicht, die das WGSL eines Shaders in Metal umwandelt. naga ist der Standard. Tint steht nur zur Ansicht da, die anderen sind wählbar. Die Wahl gilt beim nächsten Kompilieren eines Shaders."))
            }
            Section(tr("Program", "Programm")) {
                LabeledContent(tr("Version", "Version"), value: version)
                LabeledContent(tr("Chroma contract", "Chroma-Vertrag"), value: "1")
                LabeledContent(tr("WGSL translator", "WGSL-Übersetzer"), value: ShaderConverter.current.name)
                LabeledContent(tr("Graphics", "Grafikkarte"), value: MTLCreateSystemDefaultDevice()?.name ?? tr("unknown", "unbekannt"))
                LabeledContent("macOS", value: ProcessInfo.processInfo.operatingSystemVersionString)
            }
            Section(tr("Shaders", "Shader")) {
                LabeledContent(tr("Folder", "Ordner")) {
                    Text(store.library.root.path).font(.caption).textSelection(.enabled).lineLimit(2)
                }
                Button(tr("Show in Finder", "Im Finder zeigen")) { NSWorkspace.shared.activateFileViewerSelecting([store.library.root]) }
                LabeledContent(tr("Shaders", "Shader"), value: "\(store.library.items.count)")
            }
            Section(tr("Agents", "Agenten")) {
                LabeledContent(tr("Access", "Zugang"), value: mcp.isRunning ? tr("on, 127.0.0.1:\(String(mcp.port))", "an, 127.0.0.1:\(String(mcp.port))") : tr("off", "aus"))
                LabeledContent(tr("Requests", "Anfragen"), value: "\(mcp.requestCount)")
                LabeledContent(tr("Documentation", "Dokumentation"), value: ShaderKind.allCases.contains { ChromaDocs.isCustom($0) } ? tr("custom version", "eigene Fassung") : tr("built in", "eingebaut"))
            }
        }
        .formStyle(.grouped)
    }
}

/// The text agents receive as the Chroma documentation: replaceable by pasting a newer one.
private struct DocsPane: View {
    @State private var kind = ShaderKind.player
    @State private var text = ChromaDocs.current(.player)
    @State private var saved = ChromaDocs.current(.player)
    @State private var info = ""

    private var dirty: Bool { text != saved }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(tr("Shader type", "Shader-Art"), selection: $kind) {
                ForEach(ShaderKind.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(dirty)                       // save or reset first, so nothing typed is lost
            .onChange(of: kind) { _, new in text = ChromaDocs.current(new); saved = text; info = "" }
            Text(tr("Every Claude or Codex session gets this text when it connects. When the documentation on the Chroma website changes, just paste the new version here.", "Diesen Text bekommt jede Claude- oder Codex-Sitzung beim Verbinden. Ändert sich die Dokumentation auf der Chroma-Seite, einfach die neue Fassung hier einfügen."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextEditor(text: $text)
                .font(.system(.caption, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            HStack {
                Button(tr("Paste from Clipboard", "Aus Zwischenablage einfügen")) {
                    if let s = NSPasteboard.general.string(forType: .string), !s.isEmpty { text = s }
                }
                Button(tr("Reset to Built-in", "Auf Standard zurück")) {
                    ChromaDocs.resetToBuiltIn(kind)
                    text = ChromaDocs.current(kind); saved = text; info = tr("Built-in version restored.", "Eingebaute Fassung wiederhergestellt.")
                }
                .disabled(!ChromaDocs.isCustom(kind) && !dirty)
                Spacer()
                Text(info.isEmpty ? status : info).font(.caption).foregroundStyle(.secondary)
                Button(tr("Save", "Sichern")) {
                    ChromaDocs.save(text, kind)
                    text = ChromaDocs.current(kind); saved = text
                    info = tr("Saved. New sessions get this version; open ones can call get_reference.", "Gesichert. Neue Sitzungen bekommen diese Fassung; offene können get_reference aufrufen.")
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!dirty)
            }
        }
        .padding(16)
        .onChange(of: text) { _, _ in info = "" }
    }

    private var status: String {
        let kb = Double(text.utf8.count) / 1024
        let when = ChromaDocs.updatedAt(kind).map { tr(" · changed ", " · geändert ") + $0.formatted(date: .abbreviated, time: .shortened) } ?? ""
        return String(format: "%@ · %.1f KB", ChromaDocs.isCustom(kind) ? tr("custom version", "eigene Fassung") : tr("built in", "eingebaut"), kb) + when + (dirty ? tr(" · unsaved", " · ungesichert") : "")
    }
}

/// Free text with the user's own wishes, given to every agent along with the documentation.
private struct PreferencesPane: View {
    @State private var text = ChromaPreferences.current
    @State private var saved = ChromaPreferences.current
    @State private var info = ""

    private var dirty: Bool { text != saved }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Your own wishes for every shader: style, colours, what to avoid, how to work. Paste text here, for example the contents of a Markdown file. Agents get it together with the documentation.",
                    "Deine eigenen Wünsche für jeden Shader: Stil, Farben, was vermieden werden soll, wie gearbeitet wird. Füge hier Text ein, zum Beispiel den Inhalt einer Markdown-Datei. Agenten bekommen ihn zusammen mit der Dokumentation."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextEditor(text: $text)
                .font(.system(.caption, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            HStack {
                Button(tr("Paste from Clipboard", "Aus Zwischenablage einfügen")) {
                    // Added at the end, so a second paste does not throw away the first.
                    if let s = NSPasteboard.general.string(forType: .string), !s.isEmpty {
                        text = text.isEmpty ? s : text + "\n\n" + s
                    }
                }
                Button(tr("Clear", "Leeren")) { text = "" }
                    .disabled(text.isEmpty)
                Spacer()
                Text(info.isEmpty ? status : info).font(.caption).foregroundStyle(.secondary)
                Button(tr("Save", "Sichern")) { save() }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!dirty)
            }
        }
        .padding(16)
        .onChange(of: text) { _, _ in if dirty { info = "" } }
        // Leaving the page (another section, Done) keeps what was typed.
        .onDisappear { if dirty { ChromaPreferences.save(text) } }
    }

    private func save() {
        ChromaPreferences.save(text)
        saved = text
        info = tr("Saved. New sessions get it; open ones can call get_reference.", "Gesichert. Neue Sitzungen bekommen es; offene können get_reference aufrufen.")
    }

    private var status: String {
        if text.isEmpty { return tr("empty", "leer") }
        return String(format: "%.1f KB", Double(text.utf8.count) / 1024) + (dirty ? tr(" · unsaved", " · ungesichert") : "")
    }
}

private struct ConverterRow: View {
    let converter: ShaderConverter
    let selected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(converter.isAvailable ? Color.accentColor : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(converter.name).fontWeight(selected ? .semibold : .regular)
                        if converter == ShaderConverter.standard {
                            Text(tr("default", "Standard")).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Text(converter.detail).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!converter.isAvailable)
        .opacity(converter.isAvailable ? 1 : 0.55)
    }
}
