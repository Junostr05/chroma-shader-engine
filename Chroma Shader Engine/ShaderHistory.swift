import Foundation

/// One saved state of a shader (its code and its manifest).
struct VersionInfo: Codable, Identifiable, Hashable {
    var version: Int
    var date: Date
    /// Who made the change: "Claude", "Codex", "App" (the editor) or "Vorher" for a state saved before an agent's change.
    var actor: String
    /// "baseline" (the state before a change), "create", "edit", "revert" or "save".
    var kind: String
    var note: String
    var sourceLines: Int
    var changed: [String]
    /// A name given to a state worth coming back to (a checkpoint).
    var label: String? = nil
    var id: Int { version }
}

struct HistoryIndex: Codable {
    var versions: [VersionInfo] = []
    /// How many changes each actor has made (a baseline is not a change).
    var counts: [String: Int] = [:]

    var totalChanges: Int { counts.values.reduce(0, +) }
    var latest: Int { versions.last?.version ?? 0 }
}

/// Every state a shader has been in, in the hidden folder `.history` inside its own folder:
/// `index.json` and one `vNNNN.wgsl` and `vNNNN.json` per version. Nothing is ever overwritten or deleted
/// (a revert is a new version), so any earlier state can always be brought back.
nonisolated struct ShaderHistory {
    let folder: URL
    private var directory: URL { folder.appendingPathComponent(".history", isDirectory: true) }
    private var indexURL: URL { directory.appendingPathComponent("index.json") }

    init(folder: URL) { self.folder = folder }

    func load() -> HistoryIndex {
        guard let data = try? Data(contentsOf: indexURL) else { return HistoryIndex() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(HistoryIndex.self, from: data)) ?? HistoryIndex()
    }

    private func store(_ index: HistoryIndex) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(index) { try? data.write(to: indexURL, options: .atomic) }
    }

    private func files(_ version: Int) -> (source: URL, manifest: URL) {
        let n = String(format: "v%04d", version)
        return (directory.appendingPathComponent(n + ".wgsl"), directory.appendingPathComponent(n + ".json"))
    }

    func contents(of version: Int) -> (source: String, manifest: String)? {
        let f = files(version)
        guard let s = try? String(contentsOf: f.source, encoding: .utf8) else { return nil }
        return (s, (try? String(contentsOf: f.manifest, encoding: .utf8)) ?? "")
    }

    /// Adds a version. `coalesce`: when the last version is by the same actor and kind and younger than that many
    /// seconds, it is updated instead (used for the editor's saves, so typing does not make a hundred versions).
    @discardableResult
    func append(source: String, manifest: String, actor: String, kind: String, note: String,
                countAsChange: Bool = true, coalesce: TimeInterval = 0, now: Date = Date()) -> VersionInfo {
        var index = load()
        let previous = index.versions.last.flatMap { contents(of: $0.version) }
        var changed: [String] = []
        if previous?.source != source { changed.append("shader.wgsl") }
        if previous?.manifest != manifest { changed.append("manifest.json") }
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false).count

        if coalesce > 0, let last = index.versions.last, last.actor == actor, last.kind == kind,
           now.timeIntervalSince(last.date) < coalesce, index.versions.count > 1 {
            let f = files(last.version)
            try? source.write(to: f.source, atomically: true, encoding: .utf8)
            try? manifest.write(to: f.manifest, atomically: true, encoding: .utf8)
            index.versions[index.versions.count - 1].date = now
            index.versions[index.versions.count - 1].sourceLines = lines
            index.versions[index.versions.count - 1].changed = Array(Set(last.changed + changed)).sorted()
            store(index)
            return index.versions[index.versions.count - 1]
        }

        let info = VersionInfo(version: index.latest + 1, date: now, actor: actor, kind: kind, note: note,
                               sourceLines: lines, changed: changed)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let f = files(info.version)
        try? source.write(to: f.source, atomically: true, encoding: .utf8)
        try? manifest.write(to: f.manifest, atomically: true, encoding: .utf8)
        index.versions.append(info)
        if countAsChange { index.counts[actor, default: 0] += 1 }
        store(index)
        return info
    }

    func setLabel(_ label: String?, for version: Int) -> Bool {
        var index = load()
        guard let i = index.versions.firstIndex(where: { $0.version == version }) else { return false }
        index.versions[i].label = (label?.isEmpty ?? true) ? nil : label
        store(index)
        return true
    }

    /// Makes sure the state the shader is in now is the newest saved version: if it is not (it was edited by hand,
    /// or this is the first change ever), it is saved as a "baseline". Call this before every change.
    func ensureCurrentIsSaved(source: String, manifest: String) {
        let index = load()
        if let last = index.versions.last, let saved = contents(of: last.version),
           saved.source == source, saved.manifest == manifest { return }
        append(source: source, manifest: manifest, actor: "Vorher", kind: "baseline",
               note: index.versions.isEmpty ? trNow("state before the first change", "Zustand vor der ersten Änderung") : trNow("state before the change (edited by hand)", "Zustand vor der Änderung (von Hand bearbeitet)"),
               countAsChange: false)
    }
}
