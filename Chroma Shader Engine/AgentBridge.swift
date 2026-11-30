import Foundation

/// Checks a shader and its manifest the way the app runs them, without a GPU or a window: the manifest rules, what the
/// source needs, and the WGSL to MSL translation with its error line.
@MainActor
enum ShaderValidation {
    struct Check: Equatable {
        var ok: Bool
        var message = ""
        var line = 0
        var column = 0
        /// "shader.wgsl" or "manifest.json": where the problem is.
        var file = ""
        /// What the app filled in by itself (uses, libraries, undeclared params).
        var notes: [String] = []

        var summary: String {
            if ok { return "OK" + (notes.isEmpty ? "" : " (" + notes.joined(separator: "; ") + ")") }
            let place = line > 0 ? "\(file) line \(line), column \(column)" : file
            return "ERROR in \(place): \(message)"
        }
    }

    static func check(source: String, manifestJSON: String) -> Check {
        do {
            var manifest = try ShaderManifest.parse(manifestJSON)
            var notes: [String] = []
            let added = manifest.addInferred(from: source)
            if !added.isEmpty { notes.append("turned on automatically: " + added.joined(separator: ", ")) }
            let params = manifest.addMissingParams(from: source)
            if !params.isEmpty { notes.append("params not in the manifest, made 0...1 sliders: " + params.joined(separator: ", ")) }
            // A tab bar shader is compiled once for each layer it lists.
            let entries: [BarLayer?] = manifest.kind == .bar ? manifest.layers : [nil]
            for entry in entries {
                let config = manifest.bridgeConfig(entry: entry)
                let result = source.withCString { s in config.withCString { c in chroma_compile(s, c) } }
                guard let result else { return Check(ok: false, message: "the compiler returned nothing", file: "shader.wgsl") }
                defer { chroma_compile_free(result) }
                if let error = result.pointee.error {
                    return Check(ok: false, message: String(cString: error), line: Int(result.pointee.error_line),
                                 column: Int(result.pointee.error_column), file: "shader.wgsl", notes: notes)
                }
            }
            return Check(ok: true, notes: notes)
        } catch {
            return Check(ok: false, message: "\(error)", file: "manifest.json")
        }
    }
}

enum AgentError: Error, LocalizedError {
    case unknownShader(String)
    case readOnlyExample(String)
    case message(String)

    var errorDescription: String? {
        switch self {
        case .unknownShader(let n): "There is no shader called “\(n)”. Use list_shaders to see the names."
        case .readOnlyExample(let n): "“\(n)” is one of the examples that come with the app and cannot be changed. Use duplicate_shader to make an editable copy first."
        case .message(let m): m
        }
    }
}

/// What a change by an agent (or a restore) did.
struct AgentChange {
    var version: Int?                 // nil: nothing changed
    var changedFiles: [String]
    var totalChanges: Int
    var actorChanges: Int
    var previousVersion: Int?
    var check: ShaderValidation.Check
    var runtimeFailure: ShaderFailure?
    var opened: Bool
}

extension ShaderStore {
    func refreshHistory() {
        guard let item = selected else { history = []; historyCounts = [:]; return }
        let index = ShaderHistory(folder: item.url).load()
        history = index.versions.reversed()
        historyCounts = index.counts
    }

    private func item(named name: String) throws -> ShaderItem {
        library.scan()
        guard let item = library.item(named: name) else { throw AgentError.unknownShader(name) }
        return item
    }

    /// The text of a shader as it is now: the editor's, when it is the open one (it may hold edits not yet saved).
    func currentFiles(of item: ShaderItem) throws -> (source: String, manifest: String) {
        if item == selected { return (source, manifestJSON) }
        guard let files = library.read(item) else { throw AgentError.message("Could not read \(item.name).") }
        return files
    }

    /// Writes new text for a shader. The state it was in before is saved first (if it is not a saved version
    /// already), the new state is saved as a version and counted for `actor`, and the app shows the result.
    func agentChange(name: String, source: String?, manifest: String?, actor: String, kind: String, note: String,
                     show: Bool) throws -> AgentChange {
        let item = try item(named: name)
        guard !item.isExample else { throw AgentError.readOnlyExample(item.name) }
        if item == selected && dirty { save() }                      // the person's own unsaved edits are kept first
        let current = try currentFiles(of: item)
        let newSource = source ?? current.source
        let newManifest = manifest ?? current.manifest
        let history = ShaderHistory(folder: item.url)
        history.ensureCurrentIsSaved(source: current.source, manifest: current.manifest)
        let before = history.load()

        if newSource == current.source && newManifest == current.manifest {
            return AgentChange(version: nil, changedFiles: [], totalChanges: before.totalChanges,
                               actorChanges: before.counts[actor] ?? 0, previousVersion: before.latest,
                               check: ShaderValidation.check(source: newSource, manifestJSON: newManifest),
                               runtimeFailure: item == selected ? failure : nil, opened: item == selected)
        }
        try library.write(item, source: newSource, manifest: newManifest)
        let info = history.append(source: newSource, manifest: newManifest, actor: actor, kind: kind, note: note)
        let after = history.load()

        var opened = item == selected
        if item == selected {
            reloadFromDisk()
        } else if show {
            select(item)
            opened = true
        }
        refreshHistory()
        return AgentChange(version: info.version, changedFiles: info.changed, totalChanges: after.totalChanges,
                           actorChanges: after.counts[actor] ?? 0, previousVersion: before.latest,
                           check: ShaderValidation.check(source: newSource, manifestJSON: newManifest),
                           runtimeFailure: opened ? failure : nil, opened: opened)
    }

    /// A new shader folder with its first version.
    func agentCreate(name: String, source: String?, manifest: String?, actor: String, note: String) throws -> (ShaderItem, AgentChange) {
        let item = try library.create(name: name, manifest: manifest, source: source)
        guard let files = library.read(item) else { throw AgentError.message("Could not read the new shader.") }
        let history = ShaderHistory(folder: item.url)
        let info = history.append(source: files.source, manifest: files.manifest, actor: actor, kind: "create", note: note)
        let index = history.load()
        select(item)
        refreshHistory()
        return (item, AgentChange(version: info.version, changedFiles: ["shader.wgsl", "manifest.json"],
                                  totalChanges: index.totalChanges, actorChanges: index.counts[actor] ?? 0, previousVersion: nil,
                                  check: ShaderValidation.check(source: files.source, manifestJSON: files.manifest),
                                  runtimeFailure: failure, opened: true))
    }

    /// Goes back to an earlier version (the one before the newest when `version` is nil). The old state stays in the
    /// history: the restore is a new version.
    func agentRevert(name: String, to version: Int?, actor: String) throws -> AgentChange {
        let item = try item(named: name)
        guard !item.isExample else { throw AgentError.readOnlyExample(item.name) }
        if item == selected && dirty { save() }
        let current = try currentFiles(of: item)
        let history = ShaderHistory(folder: item.url)
        history.ensureCurrentIsSaved(source: current.source, manifest: current.manifest)
        let index = history.load()
        guard index.latest > 0 else { throw AgentError.message("\(item.name) has no saved versions yet.") }
        let target = version ?? (index.latest - 1)
        guard target >= 1, let old = history.contents(of: target) else {
            throw AgentError.message(version == nil
                ? "There is no version before v\(index.latest) to go back to."
                : "Version v\(target) does not exist (newest is v\(index.latest)).")
        }
        return try agentChange(name: name, source: old.source, manifest: old.manifest, actor: actor, kind: "revert",
                               note: trNow("back to v\(target)", "zurück zu v\(target)"), show: true)
    }
}
