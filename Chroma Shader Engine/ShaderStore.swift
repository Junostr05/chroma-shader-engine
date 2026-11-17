import Foundation
import Observation

enum EditorFile: String, CaseIterable, Identifiable {
    case shader = "shader.wgsl"
    case manifest = "manifest.json"
    var id: String { rawValue }
}

/// The shader on screen: which one, its text as it is being edited, whether it is saved, and what went wrong
/// with the last attempt to run it. Edits run live; the folder is watched so changes made elsewhere are picked up.
@MainActor @Observable
final class ShaderStore {
    let library = ShaderLibrary()
    let player = PlayerModel()

    var selected: ShaderItem?
    var source = ""
    var manifestJSON = ""
    var dirty = false
    /// The files changed on disk while there were unsaved edits.
    var diskChanged = false
    var failure: ShaderFailure?
    var failureInManifest = false
    /// What the app filled in for the shader (uses and libraries its source asks for, a manifest found in the text).
    var note = ""
    @ObservationIgnored private var movedManifest = false
    @ObservationIgnored private var needsSave = false
    var controls: [ParamControl] = [] {
        didSet { renderer?.paramSlots = ParamControl.slots(controls) }
    }
    var audioLevel: Float = 0
    /// "Title — Artist" of what is playing, for the window's subtitle.
    var nowPlayingTitle = ""
    var audioStatus: AudioAnalyzer.Status = .starting
    var health: ShaderHealth = .ok
    var gpuMilliseconds = 0.0
    var renderInfo = ""
    /// Set to ask the editor to put the cursor on a line.
    var jump: (file: EditorFile, line: Int, column: Int)?

    @ObservationIgnored weak var renderer: ShaderRenderer? {
        didSet {
            renderer?.player = player
            player.nowPlaying = renderer?.feed.nowPlaying
            renderer?.onAudio = { [weak self] status, level in
                guard let self else { return }
                // Only what changed is published: every write wakes the views that read it.
                if status != self.audioStatus { self.audioStatus = status }
                if abs(level - self.audioLevel) > 0.01 { self.audioLevel = level }
                let title = self.renderer?.feed.nowPlaying.track.map { "\($0.title) — \($0.artist)" } ?? ""
                if self.nowPlayingTitle != title { self.nowPlayingTitle = title }
            }
            renderer?.onHealth = { [weak self] health, gpu, info in
                guard let self else { return }
                if health != self.health { self.health = health }
                let rounded = (gpu * 10).rounded() / 10
                if rounded != self.gpuMilliseconds { self.gpuMilliseconds = rounded }
                if info != self.renderInfo { self.renderInfo = info }
            }
        }
    }
    @ObservationIgnored private var lastStamp = Date.distantPast
    @ObservationIgnored private var applyTask: Task<Void, Never>?

    init() {
        // CHROMA_EXAMPLE=1 starts with the second built-in shader (for testing).
        var first = library.items.first
        if let i = ProcessInfo.processInfo.environment["CHROMA_EXAMPLE"].flatMap({ Int($0) }), Examples.all.indices.contains(i),
           let item = library.item(named: ShaderLibrary.folderName(for: Examples.all[i])) {
            first = item
        }
        if let name = ProcessInfo.processInfo.environment["CHROMA_SHADER"], let item = library.item(named: name) { first = item }
        if let first { loadFiles(first) }
        Task { @MainActor [weak self] in
            while let store = self {
                store.poll()
                try? await Task.sleep(for: .milliseconds(700))
            }
        }
    }

    // MARK: choosing and loading

    func select(_ item: ShaderItem) {
        guard item != selected || diskChanged else { return }
        if dirty { save() }
        loadFiles(item)
        apply(keepValues: false)
    }

    private func loadFiles(_ item: ShaderItem) {
        movedManifest = false
        guard let files = library.read(item) else { return }
        selected = item
        source = files.source
        manifestJSON = files.manifest
        dirty = false
        // A file that holds the shader and its manifest together is split, and saved apart once it runs.
        if let split = Self.splitTrailingManifest(source) {
            source = split.code
            manifestJSON = split.manifest
            movedManifest = true
            dirty = true
            needsSave = true
        }
        diskChanged = false
        lastStamp = library.stamp(of: item)
    }

    func newShader() {
        if dirty { save() }
        if let item = try? library.create(name: "New Shader") {
            loadFiles(item)
            apply(keepValues: false)
        }
    }

    /// Looks at the folder: new or removed shaders, and changes made to the open one from outside.
    private func poll() {
        library.scan()
        guard let item = selected else {
            if let first = library.items.first { loadFiles(first); apply(keepValues: false) }
            return
        }
        guard library.item(named: item.name) != nil else {
            if let first = library.items.first { loadFiles(first); apply(keepValues: false) }
            return
        }
        let stamp = library.stamp(of: item)
        guard stamp > lastStamp.addingTimeInterval(0.01) else { return }
        if dirty {
            diskChanged = true
        } else {
            loadFiles(item)
            apply(keepValues: true)
        }
    }

    func reloadFromDisk() {
        guard let item = selected else { return }
        loadFiles(item)
        apply(keepValues: true)
    }

    // MARK: editing

    /// The text changed: run it after a short pause, and keep it once it runs.
    func edited() {
        dirty = true
        // A manifest pasted behind the shader's code (as Chroma shows them together) goes where it belongs.
        if let split = Self.splitTrailingManifest(source) {
            source = split.code
            manifestJSON = split.manifest
            movedManifest = true
        }
        applyTask?.cancel()
        applyTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self, !Task.isCancelled else { return }
            self.apply(keepValues: true)
            guard self.failure == nil else { return }
            try? await Task.sleep(for: .milliseconds(1500))
            if !Task.isCancelled, self.dirty, self.failure == nil, !self.diskChanged { self.save() }
        }
    }

    func save() {
        guard let item = selected else { return }
        do {
            try library.write(item, source: source, manifest: manifestJSON)
            lastStamp = library.stamp(of: item)
            dirty = false
            diskChanged = false
        } catch {
            failure = ShaderFailure(message: "could not save: \(error.localizedDescription)", line: 0, column: 0)
        }
    }

    // MARK: running

    func restartAudio() { renderer?.audio.restart() }

    func apply(keepValues: Bool = true) {
        guard let renderer else { return }
        do {
            var manifest = try ShaderManifest.parse(manifestJSON)
            let added = manifest.addInferred(from: source)
            let params = manifest.addMissingParams(from: source)
            var parts: [String] = []
            if movedManifest { parts.append("Manifest aus dem Shadertext übernommen") }
            if !added.isEmpty { parts.append("automatisch eingeschaltet: " + added.joined(separator: ", ")) }
            if !params.isEmpty { parts.append("Parameter nicht im Manifest, als Regler 0…1 angelegt: " + params.joined(separator: ", ")) }
            note = parts.joined(separator: " · ")
            failureInManifest = false
            failure = renderer.setShader(source, manifest: manifest)
            if failure == nil {
                var fresh = ParamControl.controls(for: manifest)
                if keepValues {
                    for i in fresh.indices {
                        guard let old = controls.first(where: { $0.id == fresh[i].id && $0.kind == fresh[i].kind }),
                              old.value.count == fresh[i].value.count else { continue }
                        fresh[i].value = fresh[i].kind == .float ? [min(max(old.value[0], fresh[i].min), fresh[i].max)] : old.value
                    }
                }
                controls = fresh
                renderer.paramSlots = ParamControl.slots(controls)
                if needsSave { needsSave = false; save() }
            }
        } catch {
            failureInManifest = true
            failure = ShaderFailure(message: "manifest: \(error)", line: 0, column: 0)
        }
    }

    /// Shader text that ends with a manifest (`{ "contract": 1, ... }`), maybe inside code fences: the code and the manifest.
    static func splitTrailingManifest(_ text: String) -> (code: String, manifest: String)? {
        guard let re = try? NSRegularExpression(pattern: #"(?m)^[ \t]*\{[ \t\r\n]*"contract""#) else { return nil }
        let ns = text as NSString
        guard let m = re.matches(in: text, range: NSRange(location: 0, length: ns.length)).last else { return nil }
        func unfenced(_ s: String) -> String {
            s.split(separator: "\n", omittingEmptySubsequences: false)
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }
                .joined(separator: "\n")
        }
        let tail = unfenced(ns.substring(from: m.range.location)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = tail.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              object["contract"] != nil else { return nil }
        let code = unfenced(ns.substring(to: m.range.location)).trimmingCharacters(in: .whitespacesAndNewlines)
        return (code + "\n", tail + "\n")
    }
}
