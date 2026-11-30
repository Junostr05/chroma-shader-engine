import Foundation

/// The tools the MCP server offers, and what they do.
@MainActor
enum MCPTools {
    typealias Outcome = (content: [[String: Any]], isError: Bool)

    static var instructions: String {
        [intro, ChromaPreferences.section, "# Chroma player shader documentation (complete)\n\n" + ChromaDocs.current(.player)]
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// What get_reference and the documentation resource return: the user's preferences, then the documentation.
    static var reference: String { reference(.player) }

    static func reference(_ kind: ShaderKind) -> String {
        [ChromaPreferences.section, ChromaDocs.current(kind)].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    static let kindProperty: [String: Any] = ["type": "string", "enum": ["player", "bar"],
                                              "description": "The kind of shader: player (default) or bar (the tab bar shader)."]

    private static let intro = """
    Chroma Shader Engine runs audio-reactive WGSL shaders (the Chroma shader contract) on a Mac. Each shader is a folder with \
    shader.wgsl and manifest.json. You can read and edit both; the app shows every change live. Every change you make is saved \
    as a version and counted, so nothing is lost: revert_shader goes back to the previous version or to any given one. \
    Start with get_reference if you do not know the contract, read_shader to see a shader, then edit_shader (a precise \
    replacement) or write_shader (whole files). The reply to every change has a "Check:" line with compile errors \
    (file, line, column). capture_preview shows what the shader looks like; get_status and measure_cost_map show its cost.
    There are two kinds of shader. A player shader (fn chroma) is documented below. A tab bar shader ("kind": "bar" in the \
    manifest; behind, glass, front) draws in the app's tab bar: before you write or change one, call get_reference with kind "bar". \
    create_shader takes kind. list_shaders says which kind each shader is.
    Note: the documentation below describes the whole Chroma contract. All uses work here. In this app the disc is a record drawn in code (discReal 0), the logo is the artist's name as white letters (logoReal 0), and photoReady stays 0 (no photo source; chromaPhoto is grey), so shaders must handle the not-real cases.
    """

    // MARK: definitions

    static func schema(_ properties: [String: [String: Any]], required: [String] = []) -> [String: Any] {
        ["type": "object", "properties": properties, "required": required, "additionalProperties": false]
    }
    static func string(_ description: String) -> [String: Any] { ["type": "string", "description": description] }
    static func bool(_ description: String) -> [String: Any] { ["type": "boolean", "description": description] }
    static func integer(_ description: String) -> [String: Any] { ["type": "integer", "description": description] }

    static let nameProperty = string("The shader's name (its folder name), as list_shaders shows it.")

    static var definitions: [[String: Any]] { base + MCPMore.definitions }

    private static let base: [[String: Any]] = [
        tool("get_reference", "Chroma shader contract reference",
             "The user's personal preferences (if any) and the complete Chroma shader documentation (the same text that came with the connection): function, frame inputs, helpers, manifest, libraries, params, rules.",
             schema(["kind": kindProperty]), readOnly: true),
        tool("list_shaders", "List shaders",
             "Lists the shaders in the library with their number of saved versions and of changes made, and which one is open in the app.",
             schema([:]), readOnly: true),
        tool("read_shader", "Read a shader",
             "Returns manifest.json and shader.wgsl of a shader, its newest version, and whether it compiles. With numbered=true the WGSL lines are numbered, to match compile error lines.",
             schema(["name": nameProperty, "numbered": bool("Number the WGSL lines (default false).")], required: ["name"]), readOnly: true),
        tool("write_shader", "Write a shader",
             "Replaces the text of shader.wgsl and/or manifest.json (a file you leave out stays as it is). The state before is saved as a version, the new state becomes a new version and is counted, and the app shows it live. Returns the version and a Check: line with compile errors. For small changes use edit_shader.",
             schema(["name": nameProperty,
                     "source": string("The complete new shader.wgsl."),
                     "manifest": string("The complete new manifest.json."),
                     "note": string("A short note saying what the change is, kept with the version."),
                     "show": bool("Open the shader in the app (default true).")], required: ["name"]), destructive: false),
        tool("edit_shader", "Edit a shader by replacing text",
             "In one file of a shader, replaces old_string with new_string. old_string must appear exactly once (or set replace_all). Like write_shader, it saves the version before, makes a new version and counts the change. Prefer this for changes to large shaders.",
             schema(["name": nameProperty,
                     "file": ["type": "string", "enum": ["shader.wgsl", "manifest.json"], "description": "Which file."],
                     "old_string": string("The exact text to replace."),
                     "new_string": string("The text to put in its place."),
                     "replace_all": bool("Replace every occurrence (default false)."),
                     "note": string("A short note saying what the change is.")],
                    required: ["name", "file", "old_string", "new_string"])),
        tool("create_shader", "Create a shader",
             "Creates a new shader folder (source and manifest are optional: a small starting shader is used) and opens it in the app. Its first version is saved.",
             schema(["name": string("The new shader's name."), "kind": kindProperty, "source": string("shader.wgsl"), "manifest": string("manifest.json"),
                     "note": string("A short note.")], required: ["name"])),
        tool("validate_shader", "Check a shader without saving",
             "Checks a shader.wgsl and manifest.json the way the app runs them (manifest rules, what the source needs, WGSL to MSL translation) without saving anything. Give the files directly, or only a name to check the saved one.",
             schema(["name": nameProperty, "source": string("shader.wgsl to check."), "manifest": string("manifest.json to check.")]),
             readOnly: true),
        tool("list_versions", "List the saved versions",
             "Lists every saved version of a shader (newest first) with its time, who made it, what changed and its note, and how many changes each actor has made.",
             schema(["name": nameProperty, "limit": integer("How many versions to list (default 30).")], required: ["name"]), readOnly: true),
        tool("get_version", "Read an earlier version",
             "Returns the text of one saved version of a shader.",
             schema(["name": nameProperty, "version": integer("The version number, e.g. 3 for v3."),
                     "file": ["type": "string", "enum": ["shader.wgsl", "manifest.json", "both"], "description": "Default both."]],
                    required: ["name", "version"]), readOnly: true),
        tool("revert_shader", "Go back to an earlier version",
             "Restores an earlier version: the one before the newest when version is left out (\"go back to the last version\"), or the given one. Nothing is deleted: the restore is itself a new version and is counted, so it can be undone too.",
             schema(["name": nameProperty, "version": integer("Version to restore (default: the one before the newest).")], required: ["name"])),
        tool("select_shader", "Open a shader in the app",
             "Opens a shader in the app so it runs in the preview.",
             schema(["name": nameProperty], required: ["name"])),
        tool("get_status", "Status of the running shader",
             "Which shader is open, whether it compiles and runs, what the app filled in by itself, its health and GPU numbers (live GPU time, cost at full clock, slowest frame, fps and the budget).",
             schema([:]), readOnly: true),
        tool("capture_preview", "See the preview",
             "Returns an image of what the open shader draws right now (optionally after opening another one first). The shader reacts to the music that plays on the Mac.",
             schema(["name": string("Open this shader first (optional).")]), readOnly: true),
        tool("measure_cost_map", "Find the expensive part of the picture",
             "Times the open shader tile by tile and reports which parts of the screen cost the most, as a grid of numbers (milliseconds per megapixel). The preview stops for about a second.",
             schema([:]), readOnly: true),
    ]

    static func tool(_ name: String, _ title: String, _ description: String, _ inputSchema: [String: Any],
                             readOnly: Bool = false, destructive: Bool = false) -> [String: Any] {
        ["name": name, "title": title, "description": description, "inputSchema": inputSchema,
         "annotations": ["title": title, "readOnlyHint": readOnly, "destructiveHint": destructive, "idempotentHint": readOnly,
                         "openWorldHint": false]]
    }

    // MARK: calling

    static func text(_ s: String, error: Bool = false) -> Outcome { ([["type": "text", "text": s]], error) }

    static func call(_ name: String, arguments a: [String: Any], actor: String, store: ShaderStore) async -> Outcome {
        do {
            switch name {
            case "get_reference": return text(reference((a["kind"] as? String) == "bar" ? .bar : .player))
            case "list_shaders": return text(listShaders(store))
            case "read_shader": return text(try readShader(a, store))
            case "write_shader":
                let change = try store.agentChange(name: try str(a, "name"), source: a["source"] as? String, manifest: a["manifest"] as? String,
                                                   actor: actor, kind: "edit", note: (a["note"] as? String) ?? "", show: (a["show"] as? Bool) ?? true)
                return text(describe(change, name: try str(a, "name"), actor: actor), error: false)
            case "edit_shader": return text(try editShader(a, actor: actor, store))
            case "create_shader":
                // Without files, the kind chooses the starting shader.
                let kind: ShaderKind = (a["kind"] as? String) == "bar" || (a["manifest"] as? String).map { ShaderKind.of(manifestJSON: $0) } == .bar ? .bar : .player
                let name = try str(a, "name")
                let (item, change) = try store.agentCreate(name: name, source: (a["source"] as? String) ?? kind.template,
                                                           manifest: (a["manifest"] as? String) ?? kind.defaultManifest(name: String(name.prefix(40))),
                                                           actor: actor, note: (a["note"] as? String) ?? "created")
                return text("Created “\(item.name)”.\n" + describe(change, name: item.name, actor: actor))
            case "validate_shader": return text(try validate(a, store))
            case "list_versions": return text(try listVersions(a, store))
            case "get_version": return text(try getVersion(a, store))
            case "revert_shader":
                let n = try str(a, "name")
                let change = try store.agentRevert(name: n, to: (a["version"] as? Int) ?? (a["version"] as? Double).map(Int.init), actor: actor)
                return text(describe(change, name: n, actor: actor))
            case "select_shader":
                let item = try itemNamed(try str(a, "name"), store)
                store.select(item)
                return text("Opened “\(item.name)” in the app. " + statusLine(store))
            case "get_status": return text(status(store))
            case "capture_preview": return await capture(a, store)
            case "measure_cost_map": return await costMap(store)
            default:
                if let r = await MCPMore.call(name, a, actor: actor, store: store) { return r }
                return text("Unknown tool: \(name)", error: true)
            }
        } catch {
            return text(error.localizedDescription, error: true)
        }
    }

    static func str(_ a: [String: Any], _ key: String) throws -> String {
        guard let s = a[key] as? String, !s.isEmpty else { throw AgentError.message("Missing argument “\(key)”.") }
        return s
    }

    static func itemNamed(_ name: String, _ store: ShaderStore) throws -> ShaderItem {
        store.library.scan()
        guard let item = store.library.item(named: name) else { throw AgentError.unknownShader(name) }
        return item
    }

    // MARK: reading

    private static func listShaders(_ store: ShaderStore) -> String {
        store.library.scan()
        var lines = ["Shaders in the library (\(store.library.items.count)):"]
        for item in store.library.items {
            let index = ShaderHistory(folder: item.url).load()
            let open = (item == store.selected ? "  [open in the app]" : "") + (item.isExample ? "  [built-in example]" : "")
            lines.append("- \(item.name) · \(item.kind == .bar ? "tab bar" : "player") shader · \(index.versions.count) version(s), \(index.totalChanges) change(s)\(open)")
        }
        return lines.joined(separator: "\n")
    }

    static func statusLine(_ store: ShaderStore) -> String {
        if let f = store.failure { return "It does not run: \(f.line > 0 ? "line \(f.line): " : "")\(f.message)" }
        return "It runs."
    }

    private static func readShader(_ a: [String: Any], _ store: ShaderStore) throws -> String {
        let item = try itemNamed(try str(a, "name"), store)
        let files = try store.currentFiles(of: item)
        let index = ShaderHistory(folder: item.url).load()
        var source = files.source
        if (a["numbered"] as? Bool) == true {
            let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
            source = lines.enumerated().map { String(format: "%4d  %@", $0.offset + 1, String($0.element)) }.joined(separator: "\n")
        }
        let check = ShaderValidation.check(source: files.source, manifestJSON: files.manifest)
        return """
        shader: \(item.name)\(item == store.selected ? "  (open in the app)" : "")
        kind: \(ShaderKind.of(manifestJSON: files.manifest) == .bar ? "tab bar (get_reference with kind bar)" : "player")
        newest version: \(index.latest == 0 ? "none saved yet" : "v\(index.latest)") · changes made: \(index.totalChanges)
        check: \(check.summary)
        \(item == store.selected && store.dirty ? "note: the editor holds unsaved edits; this is their text.\n" : "")
        --- manifest.json
        \(files.manifest)
        --- shader.wgsl
        \(source)
        """
    }

    private static func validate(_ a: [String: Any], _ store: ShaderStore) throws -> String {
        var source = a["source"] as? String
        var manifest = a["manifest"] as? String
        if (source == nil || manifest == nil), let name = a["name"] as? String {
            let item = try itemNamed(name, store)
            let files = try store.currentFiles(of: item)
            source = source ?? files.source
            manifest = manifest ?? files.manifest
        }
        guard let s = source else { throw AgentError.message("Give source, or the name of a saved shader.") }
        let m = manifest ?? "{ \"contract\": 1, \"name\": \"check\" }"
        return "Check: " + ShaderValidation.check(source: s, manifestJSON: m).summary
    }

    private static let dateFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    private static func listVersions(_ a: [String: Any], _ store: ShaderStore) throws -> String {
        let item = try itemNamed(try str(a, "name"), store)
        let index = ShaderHistory(folder: item.url).load()
        guard !index.versions.isEmpty else { return "\(item.name) has no saved versions yet: the first change creates them." }
        let limit = (a["limit"] as? Int) ?? 30
        var lines = ["\(item.name): \(index.versions.count) version(s), \(index.totalChanges) change(s) in total."]
        lines.append("Changes by actor: " + index.counts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        lines.append("")
        for v in index.versions.reversed().prefix(limit) {
            let what = v.changed.isEmpty ? "no file differences" : v.changed.joined(separator: " + ")
            lines.append("v\(v.version)\(v.label.map { " [checkpoint: \($0)]" } ?? "") · \(dateFormat.string(from: v.date)) · \(v.actor) · \(v.kind) · \(what) · \(v.sourceLines) lines\(v.note.isEmpty ? "" : " · " + v.note)")
        }
        return lines.joined(separator: "\n")
    }

    private static func getVersion(_ a: [String: Any], _ store: ShaderStore) throws -> String {
        let item = try itemNamed(try str(a, "name"), store)
        guard let v = (a["version"] as? Int) ?? (a["version"] as? Double).map(Int.init) else { throw AgentError.message("Missing argument “version”.") }
        guard let files = ShaderHistory(folder: item.url).contents(of: v) else { throw AgentError.message("Version v\(v) does not exist.") }
        switch a["file"] as? String {
        case "shader.wgsl": return files.source
        case "manifest.json": return files.manifest
        default: return "--- manifest.json (v\(v))\n\(files.manifest)\n--- shader.wgsl (v\(v))\n\(files.source)"
        }
    }

    // MARK: changing

    private static func editShader(_ a: [String: Any], actor: String, _ store: ShaderStore) throws -> String {
        let name = try str(a, "name")
        let file = try str(a, "file")
        guard file == "shader.wgsl" || file == "manifest.json" else { throw AgentError.message("file must be shader.wgsl or manifest.json.") }
        guard let old = a["old_string"] as? String, !old.isEmpty else { throw AgentError.message("old_string must not be empty.") }
        guard let new = a["new_string"] as? String else { throw AgentError.message("Missing argument “new_string”.") }
        let item = try itemNamed(name, store)
        let current = try store.currentFiles(of: item)
        let text = file == "shader.wgsl" ? current.source : current.manifest
        let occurrences = text.components(separatedBy: old).count - 1
        guard occurrences > 0 else { throw AgentError.message("old_string was not found in \(file). Read the file again: the text has to match exactly, including spaces.") }
        let all = (a["replace_all"] as? Bool) ?? false
        guard occurrences == 1 || all else {
            throw AgentError.message("old_string appears \(occurrences) times in \(file). Add more surrounding text to make it unique, or set replace_all.")
        }
        let replaced = text.replacingOccurrences(of: old, with: new)
        let change = try store.agentChange(name: name, source: file == "shader.wgsl" ? replaced : nil,
                                           manifest: file == "manifest.json" ? replaced : nil, actor: actor, kind: "edit",
                                           note: (a["note"] as? String) ?? "", show: true)
        return "Replaced \(all ? "\(occurrences) occurrences" : "1 occurrence") in \(file).\n" + describe(change, name: name, actor: actor)
    }

    static func describe(_ c: AgentChange, name: String, actor: String) -> String {
        var lines: [String] = []
        if let v = c.version {
            lines.append("Saved “\(name)” as v\(v): change #\(c.totalChanges) in total, #\(c.actorChanges) by \(actor).")
            lines.append("Changed: " + (c.changedFiles.isEmpty ? "nothing visible" : c.changedFiles.joined(separator: ", ")) + ".")
            if let p = c.previousVersion, p > 0 { lines.append("The state before is saved as v\(p): revert_shader goes back to it.") }
        } else {
            lines.append("Nothing changed: the new text equals the current one. (\(c.totalChanges) change(s) counted so far.)")
        }
        lines.append("Check: " + c.check.summary)
        if !c.check.ok {
            lines.append("The app keeps running the last version that compiled. Fix the error and write again.")
        } else if let f = c.runtimeFailure {
            lines.append("Metal error while loading it in the app: \(f.line > 0 ? "line \(f.line): " : "")\(f.message)")
        }
        lines.append(c.opened ? "Shown in the app." : "Saved, not opened in the app (select_shader opens it).")
        return lines.joined(separator: "\n")
    }

    // MARK: status, picture, cost

    static func status(_ store: ShaderStore) -> String {
        guard let item = store.selected else { return "No shader is open." }
        var lines = ["Open shader: \(item.name)\(store.dirty ? " (the editor holds unsaved edits)" : "")"]
        if let f = store.failure {
            let place = store.failureInManifest ? "manifest.json" : "shader.wgsl"
            lines.append("Compile: ERROR in \(place)\(f.line > 0 ? " line \(f.line), column \(f.column)" : ""): \(f.message)")
        } else {
            lines.append("Compile: OK")
        }
        if !store.note.isEmpty { lines.append("The app filled in: \(store.note)") }
        switch store.health {
        case .ok: lines.append("Health: running")
        case .slowed(let m): lines.append("Health: slowed — \(m)")
        case .stopped(let t, let d): lines.append("Health: STOPPED (\(t)) — \(d)")
        }
        let p = store.perf
        let limits = store.kind == .bar ? Governor.Limits.bar : Governor.Limits()
        lines.append(String(format: "GPU: live %.2f ms, full clock %@, slowest recent frame %.2f ms, %.0f fps (target %d). Budget %.1f ms (%.0f%% of a frame); past %.0f ms the app draws it smaller%@.",
                            p.liveMs, p.fullClockMs.map { String(format: "%.2f ms", $0) } ?? "not measured yet", p.slowestMs, p.fps, p.targetFPS,
                            limits.share * 1000 / Double(max(p.targetFPS, 1)), limits.share * 100, limits.drawSmaller * 1000,
                            store.kind == .bar ? ", past 8 ms sets it aside (all layers together)" : ""))
        lines.append("Drawn: \(store.renderInfo)")
        return lines.joined(separator: "\n")
    }

    private static func capture(_ a: [String: Any], _ store: ShaderStore) async -> Outcome {
        do {
            if let name = a["name"] as? String, !name.isEmpty {
                let item = try itemNamed(name, store)
                store.select(item)
            }
            try? await Task.sleep(for: .milliseconds(700))      // a few frames after a change
            guard let renderer = store.renderer, let png = await renderer.capturePreview() else {
                return text("The preview is not running, so there is nothing to capture. Is the shader stopped or the window closed?", error: true)
            }
            let note = statusLine(store) + " Drawn: \(store.renderInfo)."
            return ([["type": "text", "text": "Preview of “\(store.selected?.name ?? "")”. \(note)"],
                     ["type": "image", "data": png.base64EncodedString(), "mimeType": "image/png"]], false)
        } catch {
            return text(error.localizedDescription, error: true)
        }
    }

    private static func costMap(_ store: ShaderStore) async -> Outcome {
        guard let renderer = store.renderer, !store.health.isStopped else {
            return text("The shader is not running, so it cannot be timed.", error: true)
        }
        guard store.kind == .player else {
            return text("The cost map is only for player shaders so far. get_status and benchmark time a tab bar shader's layers together.", error: true)
        }
        guard let map = await renderer.measureCostMap(progress: { _ in }) else { return text("The measurement failed.", error: true) }
        store.costMap = map
        let v = map.perMegapixel
        var lines = [String(format: "Cost per tile in ms per megapixel (%d columns × %d rows, left to right, top to bottom) on %d × %d px:",
                            map.cols, map.rows, map.pixelsWide, map.pixelsHigh)]
        for r in 0..<map.rows {
            lines.append((0..<map.cols).map { String(format: "%6.2f", v[r * map.cols + $0]) }.joined(separator: " "))
        }
        if let i = map.hottestIndex, map.median > 0 {
            lines.append(String(format: "Most expensive: %@ at %.2f, %.1f× the median (%.2f).", map.regionName(i), v[i], v[i] / map.median, map.median))
        }
        return text(lines.joined(separator: "\n"))
    }
}
