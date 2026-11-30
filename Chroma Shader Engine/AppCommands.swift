import SwiftUI
import AppKit

/// The menu bar: every command of the app, with its shortcut (and no icons in the menus, as Apple's guidelines ask).
struct AppCommands: Commands {
    let store: ShaderStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @AppStorage("showEditor") private var showEditor = true
    @AppStorage("showInspector") private var showInspector = true

    private var hasShader: Bool { store.selected != nil }
    private var isOwn: Bool { store.selected.map { !$0.isExample } ?? false }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(tr("New Shader", "Neuer Shader")) { store.newShader() }
                .keyboardShortcut("n")
            Button(tr("Save", "Sichern")) { store.save() }
                .keyboardShortcut("s")
                .disabled(!store.dirty)
            Divider()
            Button(tr("Duplicate", "Duplizieren")) { if let item = store.selected { _ = try? store.duplicateToOwn(item) } }
                .keyboardShortcut("d")
                .disabled(!hasShader)
            Button(tr("Rename …", "Umbenennen …")) { store.renameRequest = store.selected }
                .keyboardShortcut("r")
                .disabled(!isOwn)
            Button(tr("Move to Trash …", "In den Papierkorb legen …")) { store.deleteRequest = store.selected }
                .keyboardShortcut(.delete)
                .disabled(!isOwn)
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button(tr("Copy All Code", "Gesamten Code kopieren")) { store.copyCurrentFile() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(!hasShader)
        }
        CommandGroup(replacing: .appSettings) {
            Button(tr("Settings …", "Einstellungen …")) { store.settingsRequest = 0 }
                .keyboardShortcut(",")
            Menu(tr("Language", "Sprache")) {
                Toggle("English", isOn: Binding(get: { !Lang.shared.isGerman }, set: { if $0 { Lang.shared.choose("en") } }))
                Toggle("Deutsch", isOn: Binding(get: { Lang.shared.isGerman }, set: { if $0 { Lang.shared.choose("de") } }))
            }
            Button(tr("Connect Agents …", "Agenten verbinden …")) { store.settingsRequest = 1 }
        }
        CommandGroup(after: .sidebar) {
            Divider()
            Button(tr("Full Screen Visualizer", "Vollbild-Visualizer")) { store.toggleVisualizer() }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(!hasShader || store.kind != .player)
            Toggle(tr("Show Editor", "Editor zeigen"), isOn: $showEditor)
                .keyboardShortcut("e", modifiers: [.command, .option])
            Toggle(tr("Show Inspector", "Informationen zeigen"), isOn: $showInspector)
                .keyboardShortcut("i", modifiers: [.command, .option])
            Divider()
            Button(store.previewDetached ? tr("Attach Preview", "Vorschau einfügen") : tr("Detach Preview", "Vorschau lösen")) {
                toggle(.preview)
            }
            .keyboardShortcut("p", modifiers: [.command, .option])
            Button(store.editorDetached ? tr("Attach Code", "Code einfügen") : tr("Detach Code", "Code lösen")) {
                toggle(.editor)
            }
            .keyboardShortcut("k", modifiers: [.command, .option])
        }
        CommandMenu(tr("Shader", "Shader")) {
            Button(tr("Reset Parameters", "Parameter zurücksetzen")) { store.resetParams() }
                .disabled(store.controls.isEmpty || store.paramsAtDefault)
            Button(tr("Reset Tilt", "Neigung zurücksetzen")) { store.resetTilt() }
            Divider()
            Divider()
            Button(store.isRecording ? tr("Stop Recording", "Aufnahme beenden") : tr("Record Preview", "Vorschau aufnehmen")) { store.toggleRecording() }
                .keyboardShortcut("r", modifiers: [.command, .option])
                .disabled(!hasShader)
            RecordSettingsPickers().disabled(store.isRecording)
            Button(tr("Save Snapshot …", "Standbild sichern …")) { store.saveSnapshot() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!hasShader)
        }
    }

    private func toggle(_ kind: DetachedKind) {
        let detached = kind == .preview ? store.previewDetached : store.editorDetached
        if detached {
            if kind == .preview { store.previewDetached = false } else { store.editorDetached = false }
            dismissWindow(id: kind.rawValue)
        } else {
            if kind == .preview { store.previewDetached = true } else { store.editorDetached = true }
            openWindow(id: kind.rawValue, value: kind.rawValue)
        }
    }
}
