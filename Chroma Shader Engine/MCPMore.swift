import QuartzCore
import Foundation
import AppKit

/// The second set of MCP tools, prompts and resources: versions, shader management, live tuning, checking.
@MainActor
enum MCPMore {
    typealias Outcome = MCPTools.Outcome

    // MARK: log of what agents did

    private static var log: [String] = []
    private static let clock: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f
    }()

    static func record(actor: String, tool: String, outcome: Outcome) {
        let first = outcome.content.first.flatMap { $0["text"] as? String }?.split(separator: "\n").first.map(String.init) ?? "(image)"
        log.append("\(clock.string(from: Date())) \(actor) · \(tool) · \(outcome.isError ? "ERROR" : "ok") · \(first.prefix(160))")
        if log.count > 300 { log.removeFirst(log.count - 300) }
    }

    // MARK: definitions

    private static func num(_ d: String) -> [String: Any] { ["type": "number", "description": d] }

    static let definitions: [[String: Any]] = [
        MCPTools.tool("diff_versions", "Compare two versions",
                      "Shows what changed between two saved versions of a shader, line by line (- removed, + added), for shader.wgsl and manifest.json. `to` defaults to the newest version, `from` to the one before it.",
                      MCPTools.schema(["name": MCPTools.nameProperty, "from": MCPTools.integer("Older version."), "to": MCPTools.integer("Newer version.")],
                                      required: ["name"]), readOnly: true),
        MCPTools.tool("label_version", "Name a checkpoint",
                      "Gives a saved version a name (\"before the glow experiment\") so it is easy to find again in list_versions. Empty label removes it. Does not count as a change.",
                      MCPTools.schema(["name": MCPTools.nameProperty, "version": MCPTools.integer("Default: the newest version."),
                                       "label": MCPTools.string("The checkpoint name.")], required: ["name", "label"])),
        MCPTools.tool("duplicate_shader", "Copy a shader",
                      "Copies a shader (its current text and manifest) to a new shader, to experiment without touching the original.",
                      MCPTools.schema(["name": MCPTools.nameProperty, "new_name": MCPTools.string("Name of the copy.")], required: ["name", "new_name"])),
        MCPTools.tool("rename_shader", "Rename a shader",
                      "Renames a shader's folder (its versions come along).",
                      MCPTools.schema(["name": MCPTools.nameProperty, "new_name": MCPTools.string("The new name.")], required: ["name", "new_name"])),
        MCPTools.tool("delete_shader", "Move a shader to the Trash",
                      "Moves a shader's folder (with all its versions) to the Trash, where the user can still get it back. Only call this when the user asked for it.",
                      MCPTools.schema(["name": MCPTools.nameProperty], required: ["name"]), destructive: true),
        MCPTools.tool("export_shader", "Export a shader as text",
                      "Returns manifest.json and shader.wgsl of a shader as one text block that import_shader (or another copy of this app) can read back.",
                      MCPTools.schema(["name": MCPTools.nameProperty], required: ["name"]), readOnly: true),
        MCPTools.tool("import_shader", "Import a shader from text",
                      "Creates a shader from text in the export_shader format: a line `--- manifest.json`, the manifest, a line `--- shader.wgsl`, the source. Use this for a shader copied from the Chroma website's workshop.",
                      MCPTools.schema(["name": MCPTools.string("Name of the new shader."), "text": MCPTools.string("The exported text.")], required: ["name", "text"])),
        MCPTools.tool("get_params", "Read the parameters",
                      "The open shader's parameters with their current value, default, range and options.",
                      MCPTools.schema([:]), readOnly: true),
        MCPTools.tool("set_params", "Set parameters live",
                      "Sets parameters of the open shader while it runs, without editing the manifest (a float: number; toggle: true/false; choice: the option text or its index; color: \"#rrggbb\"). reset=true first puts every parameter back to its default. Returns the result like get_params.",
                      MCPTools.schema(["values": ["type": "object", "description": "{ id: value, … }"],
                                       "reset": MCPTools.bool("Reset all to the manifest's defaults first.")])),
        MCPTools.tool("set_device", "Change the simulated device",
                      "Sets the phone the preview simulates (iPhone 17 Pro, iPhone SE, iPad Pro 11\") and/or portrait or landscape, and/or the tilt (-1…1 each; 0,0 = flat).",
                      MCPTools.schema(["device": MCPTools.string("Device name."), "landscape": MCPTools.bool("Landscape or portrait."),
                                       "tilt_x": num("Right side down (+) or up (-), -1…1."), "tilt_y": num("Top down/away (+), -1…1.")])),
        MCPTools.tool("capture_sequence", "See several frames over time",
                      "Returns 2 to 6 pictures of the preview, interval_ms apart (default 400), to judge animation and how it follows the music. Smaller than capture_preview.",
                      MCPTools.schema(["count": MCPTools.integer("2…6, default 4."), "interval_ms": MCPTools.integer("100…2000, default 400."),
                                       "name": MCPTools.string("Open this shader first (optional).")]), readOnly: true),
        MCPTools.tool("set_test_audio", "Use a fixed test signal as the audio",
                      "Switches the audio the shaders hear to a repeatable test signal (120 bpm kick, slow mids, shimmering treble) so pictures can be compared between changes, or back to the real system audio.",
                      MCPTools.schema(["enabled": MCPTools.bool("true: test signal, false: real audio.")], required: ["enabled"])),
        MCPTools.tool("set_audio_source", "Choose where the sound comes from",
                      "Sets the sound the shaders hear: \"system\" (what the Mac plays), \"test\" (the fixed 120 bpm signal) or \"file\" (an audio file the app plays, with path).",
                      MCPTools.schema(["source": ["type": "string", "enum": ["system", "test", "file"], "description": "Where the sound comes from."],
                                       "path": MCPTools.string("Absolute path of the audio file (for source=file).")], required: ["source"])),
        MCPTools.tool("set_bar", "Set the tab bar preview's state",
                      "For a tab bar shader: puts the mock bar into a state so it can be looked at (then capture_preview). All fields are optional.",
                      MCPTools.schema(["contracted": MCPTools.bool("The bar contracted."), "tab": MCPTools.integer("The lit tab, 0 to 2."),
                                       "capsule": MCPTools.bool("The mini player shown."), "slidAway": MCPTools.bool("The bar slid away."),
                                       "handOff": num("0…1, the player opening from the capsule."), "scroll": num("Points to scroll the page behind (negative: back).")])),
        MCPTools.tool("set_live_values", "Set values the shader hears by hand",
                      "Overrides values of the sound the shader receives (level, bass, mid, treble, energy, brightness, beat 0…1, bpm 0…200), like the Live values in the inspector. release=true gives them all up first.",
                      MCPTools.schema(["values": ["type": "object", "description": "{ field: number, … }"],
                                       "release": MCPTools.bool("Give up all overrides first.")])),
        MCPTools.tool("record_preview", "Record the preview to a video file",
                      "Records the running preview and its sound to an MP4 (H.264 or H.265 + AAC) for the given number of seconds (1…60, default 5) and returns the file's path, picture size, bit rate and frame rate. resolution is the shorter side in pixels (default: the user's setting, normally 1080p); codec h265 makes smaller files (default: the user's setting, normally h265, h264 on Intel Macs).",
                      MCPTools.schema(["seconds": num("1…60, default 5."), "path": MCPTools.string("Where to write it (default: a file in ~/Movies/Chroma)."),
                                       "resolution": ["type": "string", "enum": ["720p", "1080p", "1440p"]],
                                       "codec": ["type": "string", "enum": ["h264", "h265"]]])),
        MCPTools.tool("get_audio_state", "What the shader hears now",
                      "The current level, bass, mid, treble, energy, brightness, beat, tempo and the song that is playing, as the shader's frame fields see them.",
                      MCPTools.schema([:]), readOnly: true),
        MCPTools.tool("benchmark", "GPU time at several draw sizes",
                      "Measures the open shader's GPU time per frame at full clock speed for several draw scales (default 0.4, 0.6, 0.8, 1.0 of the device's native pixels) and says which fps each can hold within the 40 % budget. The preview stops for a few seconds.",
                      MCPTools.schema(["scales": ["type": "array", "items": ["type": "number"], "description": "Scales between 0.2 and 1."]])),
        MCPTools.tool("lint_shader", "Review a shader for contract and speed problems",
                      "Reads a shader's source and manifest (a saved one by name, or given text) and lists problems and speed risks: compile errors, unbounded or long loops, nested loops, noise and texture call counts, shader size. Counted from the text, not measured: use benchmark for real numbers.",
                      MCPTools.schema(["name": MCPTools.nameProperty, "source": MCPTools.string("shader.wgsl to review."), "manifest": MCPTools.string("manifest.json.")]),
                      readOnly: true),
        MCPTools.tool("get_logs", "What agents did recently",
                      "The recent tool calls from agents (time, who, tool, result), newest last, and the open shader's current error if there is one.",
                      MCPTools.schema(["limit": MCPTools.integer("How many entries (default 40).")]), readOnly: true),
    ]

    // MARK: calling

    static func call(_ name: String, _ a: [String: Any], actor: String, store: ShaderStore) async -> Outcome? {
        func t(_ s: String, error: Bool = false) -> Outcome { MCPTools.text(s, error: error) }
        do {
            switch name {
            case "diff_versions": return t(try diff(a, store))
            case "label_version": return t(try label(a, store))
            case "duplicate_shader": return t(try duplicate(a, actor: actor, store))
            case "rename_shader": return t(try rename(a, store))
            case "delete_shader": return t(try delete(a, store))
            case "export_shader":
                let item = try MCPTools.itemNamed(try MCPTools.str(a, "name"), store)
                let f = try store.currentFiles(of: item)
                return t("--- manifest.json\n\(f.manifest)\n--- shader.wgsl\n\(f.source)")
            case "import_shader": return t(try importShader(a, actor: actor, store))
            case "get_params": return t(paramsText(store))
            case "set_params": return t(try setParams(a, store))
            case "set_device": return t(try setDevice(a, store))
            case "capture_sequence": return await sequence(a, store)
            case "set_test_audio":
                let on = (a["enabled"] as? Bool) ?? false
                store.audioSource = on ? .testSignal : .system
                return t(on ? "The shaders now hear the fixed test signal (120 bpm). While it is on, recordings (the user's own too) have no sound: switch it off with enabled=false when you are done." : "The shaders hear the real system audio again.")
            case "set_audio_source": return t(try setAudioSource(a, store))
            case "set_bar":
                let scene = store.barScene
                if let v = a["capsule"] as? Bool { scene.capsuleShown = v }
                if let v = a["slidAway"] as? Bool { scene.slidAway = v }
                if let v = (a["handOff"] as? Double) ?? (a["handOff"] as? Int).map(Double.init) { scene.handOff = min(max(v, 0), 1) }
                if let v = (a["scroll"] as? Double) ?? (a["scroll"] as? Int).map(Double.init) { scene.scroll(by: CGFloat(v)) }
                if let v = a["contracted"] as? Bool { scene.contractedTarget = v }
                if let v = (a["tab"] as? Int) ?? (a["tab"] as? Double).map(Int.init) { scene.select(v, now: CACurrentMediaTime()) }
                return t(store.kind == .bar ? "Set. Give the springs half a second before capturing."
                                            : "Set, but the open shader is not a tab bar shader.")
            case "set_live_values":
                if (a["release"] as? Bool) == true { store.releaseOverrides() }
                for (k, v) in (a["values"] as? [String: Any]) ?? [:] {
                    guard let f = AudioAnalyzer.Field(rawValue: k), let n = (v as? Double) ?? (v as? Int).map(Double.init) else { continue }
                    store.audioOverrides[f] = Float(n)
                }
                return t("Overrides: " + (store.audioOverrides.isEmpty ? "none" : store.audioOverrides.sorted { $0.key.rawValue < $1.key.rawValue }.map { "\($0.key.rawValue) \($0.value)" }.joined(separator: ", ")))
            case "record_preview": return await recordPreview(a, store)
            case "get_audio_state": return t(audioState(store))
            case "benchmark": return t(try benchmark(a, store))
            case "lint_shader": return t(try lint(a, store))
            case "get_logs": return t(logs(a, store))
            default: return nil
            }
        } catch {
            return t(error.localizedDescription, error: true)
        }
    }

    private static func int(_ a: [String: Any], _ k: String) -> Int? { (a[k] as? Int) ?? (a[k] as? Double).map(Int.init) }

    // MARK: versions

    private static func diff(_ a: [String: Any], _ store: ShaderStore) throws -> String {
        let item = try MCPTools.itemNamed(try MCPTools.str(a, "name"), store)
        let h = ShaderHistory(folder: item.url)
        let index = h.load()
        guard index.versions.count >= 2 || int(a, "from") != nil else { throw AgentError.message("There are fewer than two versions to compare.") }
        let to = int(a, "to") ?? index.latest
        let from = int(a, "from") ?? (index.versions.last(where: { $0.version < to })?.version ?? to)
        guard let x = h.contents(of: from), let y = h.contents(of: to) else { throw AgentError.message("One of the versions does not exist.") }
        var out = ["Changes from v\(from) to v\(to) of \(item.name):"]
        for (title, old, new) in [("shader.wgsl", x.source, y.source), ("manifest.json", x.manifest, y.manifest)] {
            if old == new { out.append("\n\(title): unchanged"); continue }
            out.append("\n\(title):")
            let a = old.components(separatedBy: "\n"), b = new.components(separatedBy: "\n")
            var rows: [(Int, String)] = []
            for c in b.difference(from: a) {
                switch c {
                case .remove(let o, let e, _): rows.append((o * 2, "- \(o + 1): \(e)"))
                case .insert(let o, let e, _): rows.append((o * 2 + 1, "+ \(o + 1): \(e)"))
                }
            }
            // Removals and insertions each in their own order; line numbers are those of the old (-) and the new (+) file.
            out.append(contentsOf: rows.sorted { $0.0 < $1.0 }.prefix(300).map(\.1))
            if rows.count > 300 { out.append("… \(rows.count - 300) more changed lines") }
        }
        return out.joined(separator: "\n")
    }

    private static func label(_ a: [String: Any], _ store: ShaderStore) throws -> String {
        let item = try MCPTools.itemNamed(try MCPTools.str(a, "name"), store)
        let h = ShaderHistory(folder: item.url)
        let v = int(a, "version") ?? h.load().latest
        let text = (a["label"] as? String) ?? ""
        guard v > 0, h.setLabel(text, for: v) else { throw AgentError.message("Version v\(v) does not exist.") }
        if item == store.selected { store.refreshHistory() }
        return text.isEmpty ? "Removed the checkpoint name of v\(v)." : "v\(v) of \(item.name) is now the checkpoint “\(text)”."
    }

    // MARK: managing shaders

    private static func duplicate(_ a: [String: Any], actor: String, _ store: ShaderStore) throws -> String {
        let item = try MCPTools.itemNamed(try MCPTools.str(a, "name"), store)
        let f = try store.currentFiles(of: item)
        let (copy, change) = try store.agentCreate(name: try MCPTools.str(a, "new_name"), source: f.source, manifest: f.manifest,
                                                   actor: actor, note: "copy of \(item.name)")
        return "Copied “\(item.name)” to “\(copy.name)” and opened it.\n" + MCPTools.describe(change, name: copy.name, actor: actor)
    }

    private static func rename(_ a: [String: Any], _ store: ShaderStore) throws -> String {
        let item = try MCPTools.itemNamed(try MCPTools.str(a, "name"), store)
        let new = try store.renameShader(item, to: try MCPTools.str(a, "new_name"))
        return "Renamed “\(item.name)” to “\(new)”."
    }

    private static func delete(_ a: [String: Any], _ store: ShaderStore) throws -> String {
        let item = try MCPTools.itemNamed(try MCPTools.str(a, "name"), store)
        try store.trashShader(item)
        return "Moved “\(item.name)” to the Trash. The user can put it back from there."
    }

    private static func importShader(_ a: [String: Any], actor: String, _ store: ShaderStore) throws -> String {
        let text = try MCPTools.str(a, "text")
        guard let m = text.range(of: "--- manifest.json"), let s = text.range(of: "--- shader.wgsl"), m.upperBound <= s.lowerBound else {
            throw AgentError.message("The text needs a `--- manifest.json` section followed by a `--- shader.wgsl` section (see export_shader).")
        }
        let manifest = String(text[m.upperBound..<s.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
        let source = String(text[s.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
        let (item, change) = try store.agentCreate(name: try MCPTools.str(a, "name"), source: source, manifest: manifest, actor: actor, note: "imported")
        return "Imported as “\(item.name)”.\n" + MCPTools.describe(change, name: item.name, actor: actor)
    }

    // MARK: parameters, device

    private static func format(_ c: ParamControl) -> String {
        switch c.kind {
        case .toggle: return c.value[0] > 0.5 ? "true" : "false"
        case .choice:
            let i = Int(c.value[0]); return "\(c.options.indices.contains(i) ? c.options[i] : "?") (index \(i))"
        case .color: return "#" + c.value.prefix(3).map { String(format: "%02x", Int(($0 * 255).rounded())) }.joined()
        case .float: return String(format: "%g", Double(c.value[0]))
        }
    }

    private static func paramsText(_ store: ShaderStore) -> String {
        guard store.selected != nil else { return "No shader is open." }
        guard !store.controls.isEmpty else { return "The open shader has no parameters." }
        let defaults = Dictionary(uniqueKeysWithValues: store.defaultControls.map { ($0.id, $0) })
        var lines = ["Parameters of \(store.selected?.name ?? ""):"]
        for c in store.controls {
            var l = "- \(c.id) (\(c.kind)): \(format(c))"
            if let d = defaults[c.id] { l += " · default \(format(d))" }
            if c.kind == .float { l += String(format: " · range %g…%g", Double(c.min), Double(c.max)) }
            if c.kind == .choice { l += " · options: " + c.options.joined(separator: ", ") }
            lines.append(l)
        }
        return lines.joined(separator: "\n")
    }

    private static func setParams(_ a: [String: Any], _ store: ShaderStore) throws -> String {
        guard store.selected != nil else { throw AgentError.message("No shader is open.") }
        if (a["reset"] as? Bool) == true { store.resetParams() }
        var notes: [String] = []
        for (id, raw) in (a["values"] as? [String: Any]) ?? [:] {
            guard let i = store.controls.firstIndex(where: { $0.id == id }) else { notes.append("no parameter “\(id)”"); continue }
            var c = store.controls[i]
            switch c.kind {
            case .float:
                guard let v = (raw as? Double) ?? (raw as? Int).map(Double.init) else { notes.append("\(id): needs a number"); continue }
                c.value = [min(max(Float(v), c.min), c.max)]
            case .toggle:
                if let b = raw as? Bool { c.value = [b ? 1 : 0] }
                else if let v = raw as? Double { c.value = [v > 0.5 ? 1 : 0] }
                else { notes.append("\(id): needs true or false"); continue }
            case .choice:
                if let s = raw as? String, let k = c.options.firstIndex(of: s) { c.value = [Float(k)] }
                else if let k = raw as? Int, c.options.indices.contains(k) { c.value = [Float(k)] }
                else { notes.append("\(id): pick one of \(c.options.joined(separator: ", "))"); continue }
            case .color:
                if let s = raw as? String, let rgb = ParamControl.hex(s) { c.value = rgb }
                else { notes.append("\(id): needs \"#rrggbb\""); continue }
            }
            store.controls[i] = c
        }
        return (notes.isEmpty ? "" : "Not applied: " + notes.joined(separator: "; ") + "\n") + paramsText(store)
    }

    private static func setDevice(_ a: [String: Any], _ store: ShaderStore) throws -> String {
        let p = store.player
        if let n = a["device"] as? String {
            guard let d = DeviceProfile.all.first(where: { $0.name.lowercased() == n.lowercased() }) else {
                throw AgentError.message("Unknown device. Choose: " + DeviceProfile.all.map(\.name).joined(separator: ", "))
            }
            p.profile = d
        }
        if let l = a["landscape"] as? Bool { p.landscape = l }
        if a["tilt_x"] != nil || a["tilt_y"] != nil {
            let x = (a["tilt_x"] as? Double) ?? Double(p.tilt.x), y = (a["tilt_y"] as? Double) ?? Double(p.tilt.y)
            p.tilt = CGPoint(x: min(max(x, -1), 1), y: min(max(y, -1), 1))
        }
        return String(format: "Device: %@, %@, tilt (%.2f, %.2f).", p.profile.name, p.landscape ? "landscape" : "portrait", p.tilt.x, p.tilt.y)
    }

    // MARK: looking

    private static func sequence(_ a: [String: Any], _ store: ShaderStore) async -> Outcome {
        do {
            if let n = a["name"] as? String, !n.isEmpty { store.select(try MCPTools.itemNamed(n, store)); try? await Task.sleep(for: .milliseconds(600)) }
            let count = min(max(int(a, "count") ?? 4, 2), 6)
            let gap = min(max(int(a, "interval_ms") ?? 400, 100), 2000)
            var content: [[String: Any]] = [["type": "text", "text": "\(count) frames of “\(store.selected?.name ?? "")”, \(gap) ms apart. " + MCPTools.statusLine(store)]]
            for i in 0..<count {
                guard let r = store.renderer, let png = await r.capturePreview(maxWidth: 480) else {
                    return MCPTools.text("The preview is not running, so nothing can be captured.", error: true)
                }
                content.append(["type": "text", "text": "frame \(i + 1) (+\(i * gap) ms)"])
                content.append(["type": "image", "data": png.base64EncodedString(), "mimeType": "image/png"])
                if i < count - 1 { try? await Task.sleep(for: .milliseconds(gap)) }
            }
            return (content, false)
        } catch {
            return MCPTools.text(error.localizedDescription, error: true)
        }
    }

    private static func recordPreview(_ a: [String: Any], _ store: ShaderStore) async -> Outcome {
        let seconds = min(max((a["seconds"] as? Double) ?? Double((a["seconds"] as? Int) ?? 5), 1), 60)
        var url: URL
        if let p = a["path"] as? String, !p.isEmpty {
            url = URL(fileURLWithPath: p)
        } else {
            let dir = (FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory)
                .appendingPathComponent("Chroma", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            url = dir.appendingPathComponent("agent-\(Int(Date().timeIntervalSince1970)).mp4")
        }
        var resolution = RecordResolution.current
        if let wanted = a["resolution"] as? String {
            guard let r = RecordResolution.allCases.first(where: { $0.name == wanted }) else {
                return MCPTools.text("resolution must be 720p, 1080p or 1440p.", error: true)
            }
            resolution = r
        }
        var codec = RecordCodec.current
        if let wanted = a["codec"] as? String {
            guard wanted == "h264" || wanted == "h265" else { return MCPTools.text("codec must be h264 or h265.", error: true) }
            codec = wanted == "h265" ? .hevc : .h264
        }
        try? FileManager.default.removeItem(at: url)
        guard await store.record(seconds: seconds, to: url, resolution: resolution, codec: codec) else {
            try? FileManager.default.removeItem(at: url)
            return MCPTools.text("The recording failed (is a shader running?).", error: true)
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        var details = ""
        if let r = store.renderer?.lastRecording {
            details = String(format: " %d × %d px, %.0f Mbit/s target, %.0f frames per second.",
                             r.width, r.height, Double(r.bitRate) / 1_000_000, Double(r.frames) / seconds)
        }
        if store.recordingSilent { details += " No sound: the test signal is on." }
        return MCPTools.text("Recorded \(Int(seconds)) s to \(url.path) (\(size / 1024) KB).\(details)")
    }

    private static func setAudioSource(_ a: [String: Any], _ store: ShaderStore) throws -> String {
        switch try MCPTools.str(a, "source") {
        case "system": store.audioSource = .system; return "The shaders hear the system audio."
        case "test": store.audioSource = .testSignal; return "The shaders hear the fixed test signal. While it is on, recordings (the user's own too) have no sound: switch back to system when you are done."
        case "file":
            let path = try MCPTools.str(a, "path")
            guard FileManager.default.fileExists(atPath: path) else { throw AgentError.message("No file at \(path).") }
            let name = try store.playAudioFile(URL(fileURLWithPath: path))
            return "The shaders hear “\(name)”, played by the app."
        default: throw AgentError.message("source must be system, test or file.")
        }
    }

    private static func audioState(_ store: ShaderStore) -> String {
        guard let r = store.renderer else { return "The preview is not running." }
        let h = r.lastHeard
        return String(format: "%@ (%@)\nlevel %.2f · bass %.2f · mid %.2f · treble %.2f · energy %.2f · brightness %.2f\nbeat %.2f · beats so far %.0f · tempo %@\nplaying: %@",
                      r.audio.source == .file ? "Audio file" : (r.audio.testMode ? "Fixed test signal" : "Real system audio"), "\(r.audio.status)",
                      h.level, h.bass, h.mid, h.treble, h.energy, h.brightness, h.beat, h.beatCount,
                      h.bpm > 0 ? String(format: "%.0f bpm", h.bpm) : "unknown",
                      store.nowPlayingTitle.isEmpty ? "nothing" : store.nowPlayingTitle)
    }

    private static func benchmark(_ a: [String: Any], _ store: ShaderStore) throws -> String {
        guard let r = store.renderer, !store.health.isStopped, store.failure == nil else {
            throw AgentError.message("The shader is not running, so it cannot be timed. Check get_status.")
        }
        var scales = ((a["scales"] as? [Any]) ?? []).compactMap { ($0 as? Double) ?? ($0 as? Int).map(Double.init) }.filter { $0 >= 0.2 && $0 <= 1 }
        if scales.isEmpty { scales = [0.4, 0.6, 0.8, 1.0] }
        let rows = r.benchmark(scales: Array(scales.prefix(6)))
        guard !rows.isEmpty else { throw AgentError.message("The measurement failed.") }
        var lines = ["GPU time per frame at full clock for \(store.selected?.name ?? "the shader") (median of 36 frames):"]
        for row in rows {
            // The app lowers fps until GPU time is under 40 % of the frame interval.
            let fps = [120.0, 60, 30].first { row.ms <= 0.4 * 1000 / $0 }
            lines.append(String(format: "- scale %.2f (%d × %d px): %.2f ms · holds %@", row.scale, row.width, row.height, row.ms,
                                fps.map { String(format: "%.0f fps within the budget", $0) } ?? "less than 30 fps within the budget"))
        }
        return lines.joined(separator: "\n")
    }

    // MARK: review

    private static func lint(_ a: [String: Any], _ store: ShaderStore) throws -> String {
        var source = a["source"] as? String, manifest = a["manifest"] as? String
        if source == nil || manifest == nil, let n = a["name"] as? String {
            let f = try store.currentFiles(of: try MCPTools.itemNamed(n, store))
            source = source ?? f.source; manifest = manifest ?? f.manifest
        }
        guard let src = source else { throw AgentError.message("Give source, or the name of a saved shader.") }
        let man = manifest ?? "{ \"contract\": 1, \"name\": \"check\" }"
        var findings: [String] = []
        let check = ShaderValidation.check(source: src, manifestJSON: man)
        findings.append(check.ok ? "OK: it compiles." : "ERROR: \(check.summary)")

        let lines = src.components(separatedBy: "\n")
        var depth = 0, openFor: [Int] = []
        var maxDepth = 0
        for (i, raw) in lines.enumerated() {
            let line = raw.components(separatedBy: "//")[0]
            let n = i + 1
            if line.range(of: #"\bloop\s*\{"#, options: .regularExpression) != nil { findings.append("line \(n): `loop` without a visible bound: make sure it always exits (a stuck loop stops the GPU).") }
            if line.range(of: #"\bwhile\s*\("#, options: .regularExpression) != nil { findings.append("line \(n): `while` loop: the iteration count is not fixed; prefer a `for` with a constant bound.") }
            if let m = line.range(of: #"for\s*\(\s*var\s+\w+\s*(?::\s*\w+)?\s*=\s*\d+\s*;\s*\w+\s*(<|<=)\s*(\d+)"#, options: .regularExpression) {
                let bound = Int(line[m].components(separatedBy: CharacterSet.decimalDigits.inverted).last(where: { !$0.isEmpty }) ?? "") ?? 0
                if bound > 48 { findings.append("line \(n): `for` loop of \(bound) iterations runs for every pixel: a phone GPU may be several times slower; lower it or compute less per step.") }
                depth += 1; maxDepth = max(maxDepth, depth); openFor.append(bound)
                if depth >= 2 { findings.append("line \(n): nested loop (\(openFor.suffix(2).map(String.init).joined(separator: " × ")) = \(openFor.suffix(2).reduce(1, *)) iterations per pixel).") }
            }
            if line.contains("}") && depth > 0 && line.trimmingCharacters(in: .whitespaces) == "}" && !openFor.isEmpty { /* closes some block */ }
            if line.range(of: #"\btextureSample\s*\("#, options: .regularExpression) != nil { findings.append("line \(n): textureSample is not allowed in this contract: use textureSampleLevel(…, 0.0).") }
            if let m = line.range(of: #"chromaFbm\s*\([^,]+,\s*(\d+)"#, options: .regularExpression),
               let oct = Int(line[m].components(separatedBy: CharacterSet.decimalDigits.inverted).last(where: { !$0.isEmpty }) ?? ""), oct > 5 {
                findings.append("line \(n): chromaFbm with \(oct) octaves: each octave is a full noise call; 4–5 is usually enough.")
            }
        }
        // Nesting depth is only an estimate (it does not track braces), so it is only used for the message above.
        let uses = (try? ShaderManifest.parse(man))?.uses ?? []
        let facts = ShaderFacts.read(src, uses: uses)
        findings.append("Counted: \(facts.lines) lines, \(facts.loopBounds.count) literal for-loop(s) (bounds \(facts.loopBounds.map(String.init).joined(separator: ", "))), \(facts.noiseSites) noise call sites, \(facts.mathSites) transcendental calls (sin, exp, pow …), \(facts.textureSites) texture reads.")
        if facts.noiseSites > 6 { findings.append("Many noise calls (\(facts.noiseSites)): noise is usually the most expensive part of a shader.") }
        if facts.textureSites > 16 { findings.append("Many texture reads (\(facts.textureSites)).") }
        if src.utf8.count > 100_000 { findings.append("The source is \(src.utf8.count / 1024) KB; the limit is 128 KB.") }
        if let big = facts.biggestFunctions.first { findings.append("Biggest function: \(big.name) (\(big.lines) lines).") }
        if facts.usesPrevious { findings.append("Uses `previous`: it makes the shader draw into a 16-bit float target and copy it to the screen, costing a little extra.") }
        return findings.joined(separator: "\n")
    }

    private static func logs(_ a: [String: Any], _ store: ShaderStore) -> String {
        let limit = min(max(int(a, "limit") ?? 40, 1), 300)
        var out = log.isEmpty ? ["No tool calls yet."] : Array(log.suffix(limit))
        if let f = store.failure {
            out.append("Current error in \(store.failureInManifest ? "manifest.json" : "shader.wgsl")\(f.line > 0 ? " line \(f.line)" : ""): \(f.message)")
        }
        return out.joined(separator: "\n")
    }

    // MARK: resources

    static func resources(_ store: ShaderStore?) -> [[String: Any]] {
        var list: [[String: Any]] = [["uri": "chroma://docs/shader-contract", "name": "chroma-shader-docs", "title": "Chroma shader documentation",
                                      "mimeType": "text/markdown",
                                      "description": "The complete Chroma shader contract: function, frame inputs, helpers, manifest, libraries, params."],
                                     ["uri": "chroma://docs/tab-bar-shaders", "name": "chroma-tab-bar-docs", "title": "Chroma tab bar shader documentation",
                                      "mimeType": "text/markdown", "description": "The tab bar shader contract (Part C) with the parts it builds on."]]
        if let store {
            store.library.scan()
            for item in store.library.items {
                list.append(["uri": "chroma://shader/" + (item.name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? item.name),
                             "name": "shader-" + item.name, "title": "Shader: " + item.name, "mimeType": "text/plain",
                             "description": "manifest.json and shader.wgsl of \(item.name)"])
            }
        }
        return list
    }

    static func readResource(_ uri: String, _ store: ShaderStore?) -> String? {
        if uri == "chroma://docs/shader-contract" { return MCPTools.reference }
        if uri == "chroma://docs/tab-bar-shaders" { return MCPTools.reference(.bar) }
        let prefix = "chroma://shader/"
        guard uri.hasPrefix(prefix), let store, let name = String(uri.dropFirst(prefix.count)).removingPercentEncoding,
              let item = store.library.item(named: name), let f = try? store.currentFiles(of: item) else { return nil }
        return "--- manifest.json\n\(f.manifest)\n--- shader.wgsl\n\(f.source)"
    }

    // MARK: prompts

    static let prompts: [[String: Any]] = [
        ["name": "optimize_shader", "title": "Make a shader cheaper", "description": "Bring a shader under the GPU budget without changing how it looks.",
         "arguments": [["name": "name", "description": "The shader's name", "required": true]]],
        ["name": "new_shader", "title": "Write a new shader", "description": "Create a new audio-reactive shader from an idea.",
         "arguments": [["name": "idea", "description": "What it should look like and how it reacts to the music", "required": true]]],
        ["name": "review_shader", "title": "Review a shader", "description": "Check a shader against the contract and for problems on phones.",
         "arguments": [["name": "name", "description": "The shader's name", "required": true]]],
        ["name": "port_from_chroma", "title": "Bring in a Chroma shader", "description": "Import a shader copied from the Chroma website and make it run here.",
         "arguments": [["name": "name", "description": "Name for the shader", "required": true]]],
    ]

    static func prompt(_ name: String, _ args: [String: Any]) -> [String: Any]? {
        let n = (args["name"] as? String) ?? "", idea = (args["idea"] as? String) ?? ""
        let text: String
        switch name {
        case "optimize_shader":
            text = "Make the shader “\(n)” cheaper without changing how it looks. Steps: read_shader, get_status and benchmark to see the cost, measure_cost_map to find the expensive part of the picture, lint_shader for loops and noise. Change one thing at a time with edit_shader and a short note, check the Check: line, compare with capture_preview (use set_test_audio so the pictures are comparable), and benchmark again. Aim for the GPU time under 40 % of the frame interval at scale 0.6. If a change makes it look worse, revert_shader. Finish with a short summary of what you changed and the before/after numbers."
        case "new_shader":
            text = "Write a new Chroma shader: \(idea)\n\nFirst read the documentation (it came with the connection; get_reference returns it again). create_shader with a first version, then iterate: edit_shader, check the Check: line, capture_sequence with set_test_audio on to see how it moves with the beat, then benchmark. Add parameters to the manifest for what the user may want to tweak. Keep it under the GPU budget."
        case "review_shader":
            text = "Review the shader “\(n)”: read_shader (numbered), lint_shader, get_status, and capture_preview. Report problems against the Chroma contract, risks on slower phone GPUs, and clear improvements. Do not change anything unless asked; list the changes you would make."
        case "port_from_chroma":
            text = "The user pasted a shader from the Chroma website's workshop and wants it to run here as “\(n)”. If you do not have the shader text and manifest yet, ask for them. Then import_shader (or create_shader), read the Check: line and fix any errors with edit_shader, and capture_preview to confirm it draws. Chroma shaders should run 1:1: do not change their look, only what is needed to make them compile."
        default: return nil
        }
        return ["description": name, "messages": [["role": "user", "content": ["type": "text", "text": text]]]]
    }
}
