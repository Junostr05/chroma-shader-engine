import SwiftUI
import AppKit

/// The shaders in the library.
struct SidebarView: View {
    let store: ShaderStore

    var body: some View {
        List(selection: selection) {
            Section("Shader") {
                ForEach(store.library.items) { item in
                    Label(item.name, systemImage: "wand.and.stars")
                        .tag(item.id)
                        .contextMenu {
                            Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                        }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 12) {
                Button { store.newShader() } label: { Label("Neuer Shader", systemImage: "plus") }
                    .buttonStyle(.borderless)
                Spacer()
                Button { NSWorkspace.shared.open(store.library.root) } label: { Image(systemName: "folder") }
                    .buttonStyle(.borderless)
                    .help("Shader-Ordner im Finder zeigen")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(.bar)
        }
    }

    private var selection: Binding<String?> {
        Binding(
            get: { store.selected?.id },
            set: { id in
                if let id, let item = store.library.items.first(where: { $0.id == id }) { store.select(item) }
            })
    }
}
