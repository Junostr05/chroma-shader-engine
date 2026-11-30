import SwiftUI
import AppKit

/// The shaders in the library.
struct SidebarView: View {
    let store: ShaderStore
    @State private var newName = ""
    @State private var errorText: String?

    var body: some View {
        List(selection: selection) {
            Section(tr("My Shaders", "Meine Shader")) {
                if own.isEmpty {
                    Text(tr("None yet. Create one with New Shader.", "Noch keine. Lege einen mit „Neuer Shader“ an."))
                        .font(.callout).foregroundStyle(.secondary)
                }
                ForEach(own) { row($0) }
            }
            // The examples that come with the app: always below everything you made yourself.
            Section(tr("Examples", "Beispiele")) {
                ForEach(store.library.exampleItems.filter { $0.kind == store.sidebarKind }) { row($0) }
            }
        }
        .listStyle(.sidebar)
        .id(store.sidebarKind)       // a list of its own per kind: swapping the rows of one table under its selection upsets it
        .safeAreaInset(edge: .top, spacing: 0) {
            Picker(tr("Shader type", "Shader-Art"), selection: Binding(get: { store.sidebarKind }, set: { store.showKind($0) })) {
                ForEach(ShaderKind.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .onChange(of: store.renameRequest) { _, item in if let item { newName = item.name } }
        .alert(tr("Rename shader", "Shader umbenennen"), isPresented: Binding(get: { store.renameRequest != nil }, set: { if !$0 { store.renameRequest = nil } })) {
            TextField(tr("Name", "Name"), text: $newName)
            Button(tr("Rename", "Umbenennen")) {
                if let item = store.renameRequest {
                    do { try store.renameShader(item, to: newName) } catch { errorText = error.localizedDescription }
                }
                store.renameRequest = nil
            }
            Button(tr("Cancel", "Abbrechen"), role: .cancel) { store.renameRequest = nil }
        }
        .confirmationDialog(tr("Move “\(store.deleteRequest?.name ?? "")” to the Trash?", "„\(store.deleteRequest?.name ?? "")“ in den Papierkorb legen?"),
                            isPresented: Binding(get: { store.deleteRequest != nil }, set: { if !$0 { store.deleteRequest = nil } }), titleVisibility: .visible) {
            Button(tr("Move to Trash", "In den Papierkorb legen"), role: .destructive) {
                if let item = store.deleteRequest { do { try store.trashShader(item) } catch { errorText = error.localizedDescription } }
                store.deleteRequest = nil
            }
            Button(tr("Cancel", "Abbrechen"), role: .cancel) { store.deleteRequest = nil }
        } message: {
            Text(tr("The shader and its history will be in the Trash, where you can get them back.", "Der Shader samt Verlauf liegt dann im Papierkorb und lässt sich von dort zurückholen."))
        }
        .alert(tr("That did not work", "Das hat nicht geklappt"), isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("OK") { errorText = nil }
        } message: { Text(errorText ?? "") }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 12) {
                Button { store.newShader() } label: { Label(tr("New Shader", "Neuer Shader"), systemImage: "plus") }
                    .glassButtonStyle(prominent: true)     // always the accent colour: the main action of the sidebar
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                Spacer()
                Button { NSWorkspace.shared.open(store.library.root) } label: { Image(systemName: "folder") }
                    .buttonStyle(.borderless)
                    .help(tr("Show the shader folder in Finder", "Shader-Ordner im Finder zeigen"))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(.bar)
        }
    }

    private var own: [ShaderItem] { store.library.ownItems.filter { $0.kind == store.sidebarKind } }

    private func row(_ item: ShaderItem) -> some View {
        Label(item.name, systemImage: item.isExample ? "sparkles" : "wand.and.stars")
            .fontWeight(item.id == store.selected?.id ? .semibold : .regular)
            .tag(item.id)
            .contextMenu {
                if item.isExample {
                    Button(tr("Duplicate to My Shaders", "In „Meine Shader“ duplizieren")) { _ = try? store.duplicateToOwn(item) }
                } else {
                    Button(tr("Rename …", "Umbenennen …")) { newName = item.name; store.renameRequest = item }
                    Button(tr("Show in Finder", "Im Finder zeigen")) { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                    Divider()
                    Button(tr("Move to Trash …", "In den Papierkorb legen …"), role: .destructive) { store.deleteRequest = item }
                }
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
