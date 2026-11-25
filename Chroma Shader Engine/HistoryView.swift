import SwiftUI

private let versionTime: DateFormatter = {
    let f = DateFormatter(); f.dateStyle = .short; f.timeStyle = .medium; return f
}()

/// The newest three versions of the open shader, with a way back, and a button for the complete list.
struct HistorySection: View {
    let store: ShaderStore
    @State private var showAll = false

    var body: some View {
        Section {
            if store.history.isEmpty {
                Text(tr("No versions yet. The first change creates them.", "Noch keine Versionen. Die erste Änderung legt sie an.")).font(.caption).foregroundStyle(.secondary)
            } else {
                let total = store.historyCounts.values.reduce(0, +)
                Text(tr("\(total) changes: ", "\(total) Änderungen: ") + store.historyCounts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(store.history.prefix(3)) { v in VersionRow(store: store, version: v, isCurrent: v.version == store.history.first?.version) }
                if store.history.count > 3 {
                    Button(tr("All \(store.history.count) versions …", "Alle \(store.history.count) Versionen …")) { showAll = true }.buttonStyle(.link)
                }
            }
        } header: {
            HStack {
                Text(tr("History", "Verlauf"))
                Spacer()
                Button { showAll = true } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.borderless)
                    .help(tr("Show all versions", "Alle Versionen anzeigen"))
                    .disabled(store.history.isEmpty)
            }
        }
        .sheet(isPresented: $showAll) { HistorySheet(store: store) { showAll = false } }
    }
}

struct VersionRow: View {
    let store: ShaderStore
    let version: VersionInfo
    let isCurrent: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text("v\(version.version) · \(actorLabel(version.actor))\(isCurrent ? tr(" · current", " · aktuell") : "")\(version.label.map { " · ⚑ \($0)" } ?? "")").font(.callout)
                Text(versionTime.string(from: version.date) + (version.note.isEmpty ? "" : " · " + version.note))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            if !isCurrent {
                Button(tr("Restore", "Wiederherstellen")) {
                    if let n = store.selected?.name { _ = try? store.agentRevert(name: n, to: version.version, actor: "App") }
                }
                .controlSize(.small)
            }
        }
    }
}

/// Every saved version, with what it contained.
struct HistorySheet: View {
    let store: ShaderStore
    var close: () -> Void
    @State private var selection: Int?
    @State private var file = 0

    private var contents: (source: String, manifest: String)? {
        guard let item = store.selected, let v = selection else { return nil }
        return ShaderHistory(folder: item.url).contents(of: v)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading) {
                    Text(tr("History of \(store.selected?.name ?? "")", "Verlauf von \(store.selected?.name ?? "")")).font(.title3.bold())
                    Text(tr("\(store.history.count) versions · ", "\(store.history.count) Versionen · ") + store.historyCounts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(tr("Done", "Fertig"), action: close).keyboardShortcut(.defaultAction)
            }
            .padding(16)
            Divider()
            HSplitView {
                List(store.history, selection: $selection) { v in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("v\(v.version)").font(.callout.bold())
                            Text(actorLabel(v.actor))
                            Spacer()
                            Text(v.kind).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(versionTime.string(from: v.date)).font(.caption).foregroundStyle(.secondary)
                        if !v.changed.isEmpty || !v.note.isEmpty {
                            Text((v.changed.joined(separator: " + ")) + (v.note.isEmpty ? "" : " · " + v.note))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    .tag(v.version)
                }
                .frame(minWidth: 260, idealWidth: 300)
                VStack(alignment: .leading, spacing: 8) {
                    if let c = contents, let v = selection {
                        HStack {
                            Picker("", selection: $file) { Text("shader.wgsl").tag(0); Text("manifest.json").tag(1) }
                                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 260)
                            Spacer()
                            if v != store.history.first?.version {
                                Button(tr("Restore this version", "Diese Version wiederherstellen")) {
                                    if let n = store.selected?.name { _ = try? store.agentRevert(name: n, to: v, actor: "App") }
                                }
                            }
                        }
                        ScrollView([.vertical, .horizontal]) {
                            Text(file == 0 ? c.source : c.manifest)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                        }
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                    } else {
                        Text(tr("Select a version on the left to see its content.", "Version links auswählen, um ihren Inhalt zu sehen.")).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .padding(12)
                .frame(minWidth: 340)
            }
        }
        .frame(width: 820, height: 560)
        .onAppear { selection = store.history.first?.version }
    }
}
