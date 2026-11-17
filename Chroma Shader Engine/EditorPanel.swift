import SwiftUI

/// The editor for the open shader: its two files, live errors, and where it is saved.
struct EditorPanel: View {
    let store: ShaderStore
    @State private var file: EditorFile = .shader

    var body: some View {
        VStack(spacing: 0) {
            header
            if store.diskChanged { diskBanner }
            CodeEditor(
                text: binding,
                language: file == .shader ? .wgsl : .json,
                errorLine: errorLine,
                jump: store.jump.flatMap { $0.file == file ? ($0.line, $0.column) : nil },
                onJumpHandled: { store.jump = nil },
                onEdit: { store.edited() })
                .id("\(store.selected?.name ?? "")/\(file.rawValue)")
            errorBar
        }
        .frame(minWidth: 380)
        .background(.background)
        // Command-S saves.
        .background(Button("") { store.save() }.keyboardShortcut("s", modifiers: .command).opacity(0))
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

    private var header: some View {
        HStack(spacing: 10) {
            Picker("", selection: $file) {
                ForEach(EditorFile.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 260)
            Spacer()
            if store.dirty {
                Circle().fill(.orange).frame(width: 8, height: 8).help("Nicht gesichert")
            }
            Button("Sichern") { store.save() }
                .disabled(!store.dirty)
        }
        .padding(8)
    }

    private var diskBanner: some View {
        HStack {
            Text("Die Dateien wurden außerhalb geändert.").font(.caption)
            Spacer()
            Button("Neu laden") { store.reloadFromDisk() }
            Button("Meine behalten") { store.save() }
        }
        .padding(8)
        .background(.yellow.opacity(0.2))
    }

    @ViewBuilder
    private var errorBar: some View {
        if let f = store.failure {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.line > 0 ? "Zeile \(f.line), Spalte \(f.column)" : (store.failureInManifest ? "Manifest" : "Shader"))
                        .font(.caption.bold())
                    Text(f.message).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                }
                Spacer()
                if f.line > 0 {
                    Button("Zur Zeile") { store.jump = (.shader, f.line, max(f.column, 1)); file = .shader }
                } else if store.failureInManifest && file != .manifest {
                    Button("Manifest") { file = .manifest }
                }
            }
            .padding(8)
            .background(.red.opacity(0.12))
        } else {
            HStack {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("Läuft").font(.caption)
                Spacer()
            }
            .padding(8)
        }
    }
}
