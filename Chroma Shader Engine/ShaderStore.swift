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
    var controls: [ParamControl] = [] {
        didSet { renderer?.paramSlots = ParamControl.slots(controls) }
    }
    var audioLevel: Float = 0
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
                self?.audioStatus = status
                self?.audioLevel = level
            }
            renderer?.onHealth = { [weak self] health, gpu, info in
                self?.health = health
                self?.gpuMilliseconds = gpu
                self?.renderInfo = info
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
        guard let files = library.read(item) else { return }
        selected = item
        source = files.source
        manifestJSON = files.manifest
        dirty = false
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
            let manifest = try ShaderManifest.parse(manifestJSON)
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
            }
        } catch {
            failureInManifest = true
            failure = ShaderFailure(message: "manifest: \(error)", line: 0, column: 0)
        }
    }
}
