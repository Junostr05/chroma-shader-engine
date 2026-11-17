import SwiftUI

/// The editor for the open shader: its two files, live errors, and whether it is saved.
struct EditorPanel: View {
    let store: ShaderStore
    @State private var file: EditorFile = .shader

    var body: some View {
        VStack(spacing: 0) {
            Picker("Datei", selection: $file) {
                ForEach(EditorFile.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(10)

            if store.diskChanged { diskBanner }
            Divider()
            CodeEditor(
                text: binding,
                language: file == .shader ? .wgsl : .json,
                errorLine: errorLine,
                jump: store.jump.flatMap { $0.file == file ? ($0.line, $0.column) : nil },
                onJumpHandled: { store.jump = nil },
                onEdit: { store.edited() })
                .id("\(store.selected?.name ?? "")/\(file.rawValue)")
            Divider()
            statusBar
        }
        .background(Color(nsColor: .textBackgroundColor))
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

    private var diskBanner: some View {
        HStack(spacing: 10) {
            Label("Die Dateien wurden außerhalb geändert.", systemImage: "arrow.triangle.2.circlepath")
                .font(.callout)
            Spacer()
            Button("Neu laden") { store.reloadFromDisk() }
            Button("Meine behalten") { store.save() }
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
                    Text(f.line > 0 ? "Zeile \(f.line), Spalte \(f.column)" : (store.failureInManifest ? "Manifest" : "Shader"))
                        .font(.callout.bold())
                    Text(f.message)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 8)
                if f.line > 0 {
                    Button("Zur Zeile") { store.jump = (.shader, f.line, max(f.column, 1)); file = .shader }
                } else if store.failureInManifest && file != .manifest {
                    Button("Manifest zeigen") { file = .manifest }
                }
            } else {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Läuft").font(.callout)
                    if !store.note.isEmpty {
                        Text(store.note).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
            }
            if store.dirty {
                Text("Ungesichert").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
    }
}
