import SwiftUI
import AppKit

/// The editor for the open shader: its two files, live errors, and whether it is saved.
struct EditorPanel: View {
    let store: ShaderStore
    var onDetach: (() -> Void)?
    private var file: EditorFile {
        get { store.editorFile }
        nonmutating set { store.editorFile = newValue }
    }
    private var fileBinding: Binding<EditorFile> { Binding(get: { store.editorFile }, set: { store.editorFile = $0 }) }
    @State private var copied = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                GlassTabBar(tabs: Array(EditorFile.allCases), title: { $0.rawValue }, selection: fileBinding)
                Button { copyAll() } label: {
                    Label(copied ? tr("Copied", "Kopiert") : tr("Copy", "Kopieren"), systemImage: copied ? "checkmark" : "doc.on.doc")
                        .labelStyle(.iconOnly)
                }
                .glassButtonStyle()
                .controlSize(.large)
                .help(copied ? tr("Copied", "Kopiert") : tr("Copy the whole content of \(file.rawValue)", "Den ganzen Inhalt von \(file.rawValue) kopieren"))
                if let onDetach {
                    Button(action: onDetach) { Image(systemName: "arrow.up.forward.app") }
                        .glassButtonStyle()
                        .controlSize(.large)
                        .help(tr("Detach the code into its own window", "Den Code in ein eigenes Fenster lösen"))
                }
            }
            .padding(10)

            if store.selected?.isExample == true { exampleBanner }
            if store.diskChanged { diskBanner }
            Divider()
            CodeEditor(
                text: binding,
                language: file == .shader ? .wgsl : .json,
                errorLine: errorLine,
                jump: store.jump.flatMap { $0.file == file ? ($0.line, $0.column) : nil },
                onJumpHandled: { store.jump = nil },
                onEdit: { store.edited() },
                isEditable: store.selected?.isExample != true)
                .id("\(store.selected?.name ?? "")/\(file.rawValue)")
            Divider()
            statusBar
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    /// Puts the whole text of the file on show (the shader or the manifest) on the clipboard.
    private func copyAll() {
        let text = file == .shader ? store.source : store.manifestJSON
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }

    private var binding: Binding<String> {
        Binding(
            get: { file == .shader ? store.source : store.manifestJSON },
            set: { v in
                if file == .shader { store.source = v } else { store.manifestJSON = v }
            })
    }

    /// The failure's line, when it belongs to the file on show.
    private var errorLine: Int {
        guard let f = store.failure else { return 0 }
        return (f.line > 0 && !store.failureInManifest && file == .shader) ? f.line : 0
    }

    private var exampleBanner: some View {
        HStack(spacing: 10) {
            Label(tr("Built-in example: read-only.", "Mitgeliefertes Beispiel: schreibgeschützt."), systemImage: "lock")
                .font(.callout)
            Spacer()
            Button(tr("Duplicate to Edit", "Zum Bearbeiten duplizieren")) {
                if let item = store.selected { _ = try? store.duplicateToOwn(item) }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.quaternary)
    }

    private var diskBanner: some View {
        HStack(spacing: 10) {
            Label(tr("The files were changed outside the app.", "Die Dateien wurden außerhalb geändert."), systemImage: "arrow.triangle.2.circlepath")
                .font(.callout)
            Spacer()
            Button(tr("Reload", "Neu laden")) { store.reloadFromDisk() }
            Button(tr("Keep mine", "Meine behalten")) { store.save() }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.yellow.opacity(0.18))
    }

    private var statusBar: some View {
        HStack(alignment: .top, spacing: 8) {
            if let f = store.failure {
                Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.line > 0 ? tr("Line \(f.line), column \(f.column)", "Zeile \(f.line), Spalte \(f.column)") : (store.failureInManifest ? "Manifest" : "Shader"))
                        .font(.callout.bold())
                    Text(f.message)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 8)
                if f.line > 0 {
                    Button(tr("Go to line", "Zur Zeile")) { store.jump = (.shader, f.line, max(f.column, 1)); file = .shader }
                } else if store.failureInManifest && file != .manifest {
                    Button(tr("Show manifest", "Manifest zeigen")) { file = .manifest }
                }
            } else {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Running", "Läuft")).font(.callout)
                    if !store.note.isEmpty {
                        Text(store.note).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
            }
            if store.dirty {
                Text(tr("Unsaved", "Ungesichert")).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
    }
}
