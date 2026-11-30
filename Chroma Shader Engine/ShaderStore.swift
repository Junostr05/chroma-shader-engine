import MetalKit
import Foundation
import AppKit
import UniformTypeIdentifiers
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
    /// The sidebar's tab: which kind of shader is listed and made.
    var sidebarKind = ShaderKind.player
    /// The kind of the shader that is running.
    var kind = ShaderKind.player
    let barScene = BarScene()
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
    /// The manifest the open shader runs with (what the app filled in included): the source of the parameter defaults.
    @ObservationIgnored var runningManifest: ShaderManifest?
    var audioLevel: Float = 0
    /// "Title — Artist" of what is playing, for the window's subtitle.
    var nowPlayingTitle = ""
    var audioStatus: AudioAnalyzer.Status = .starting
    var health: ShaderHealth = .ok
    // The analysis.
    var perf = PerfStats()
    var costMap: CostMap?
    var showCostMap = false
    /// The preview and the code editor can live in windows of their own.
    var previewDetached = false
    /// Asked for from the menu bar (the views react): rename or trash a shader, open the settings on a tab.
    var renameRequest: ShaderItem?
    var deleteRequest: ShaderItem?
    var settingsRequest: Int?
    /// Where the sound comes from, the audio file in use, and values set by hand (the sound section in the inspector).
    var audioSource: AudioAnalyzer.Source = .system {
        didSet { renderer?.audio.source = audioSource }
    }
    var audioFileName = ""
    var audioFilePlaying = false
    var audioOverrides: [AudioAnalyzer.Field: Float] = [:] {
        didSet { renderer?.audio.overrides = audioOverrides }
    }
    var isRecording = false
    var recordingStart = Date()
    var recordingSilent = false
    @ObservationIgnored var recordingTemp: URL?
    /// Which file the editor shows.
    var editorFile: EditorFile = .shader
    var editorDetached = false
    var costMapProgress: Double?
    var summaryState: SummaryState = .idle
    var findings: [String] = []
    // The saved versions of the open shader (newest first) and how many changes each actor has made.
    var history: [VersionInfo] = []
    var historyCounts: [String: Int] = [:]
    enum SummaryState {
        case idle, working
        case summary(String)
        case unavailable(String)
        case failed(String)
        var isWorking: Bool { if case .working = self { true } else { false } }
    }
    var gpuMilliseconds = 0.0
    var renderInfo = ""
    /// Set to ask the editor to put the cursor on a line.
    var jump: (file: EditorFile, line: Int, column: Int)?

    @ObservationIgnored weak var shaderView: MTKView?
    @ObservationIgnored private let visualizer = Visualizer()

    /// The shader alone on the whole screen (Escape ends it).
    func toggleVisualizer() {
        if visualizer.isOn { visualizer.exit() }
        else if kind == .player, let shaderView, let renderer { visualizer.enter(view: shaderView, renderer: renderer) }
    }

    @ObservationIgnored weak var renderer: ShaderRenderer? {
        didSet {
            renderer?.audio.source = audioSource
            renderer?.audio.overrides = audioOverrides
            renderer?.player = player
            renderer?.barScene = barScene
            barScene.nowPlaying = renderer?.feed.nowPlaying
            player.nowPlaying = renderer?.feed.nowPlaying
            renderer?.onAudio = { [weak self] status, level in
                guard let self else { return }
                // Only what changed is published: every write wakes the views that read it.
                if status != self.audioStatus { self.audioStatus = status }
                if abs(level - self.audioLevel) > 0.01 { self.audioLevel = level }
                let title = self.renderer?.feed.nowPlaying.track.map { "\($0.title) — \($0.artist)" } ?? ""
                if self.nowPlayingTitle != title { self.nowPlayingTitle = title }
            }
            renderer?.onStats = { [weak self] stats in
                guard let self, stats != self.perf else { return }
                self.perf = stats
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
        let itsKind = ShaderKind.of(manifestJSON: files.manifest)
        if sidebarKind != itsKind { sidebarKind = itsKind }
        UserDefaults.standard.set(item.id, forKey: "lastShader." + sidebarKind.rawValue)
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
        refreshHistory()
    }

    /// The sidebar's tab was chosen: open the shader last open there.
    func showKind(_ kind: ShaderKind) {
        sidebarKind = kind
        guard selected == nil || ShaderKind.of(manifestJSON: manifestJSON) != kind else { return }
        let items = library.items.filter { $0.kind == kind }
        let last = UserDefaults.standard.string(forKey: "lastShader." + kind.rawValue)
        if let item = items.first(where: { $0.id == last }) ?? items.first { select(item) }
    }

    func newShader() {
        if dirty { save() }
        let name = sidebarKind == .bar ? "New Bar Shader" : "New Shader"
        if let item = try? library.create(name: name, manifest: sidebarKind.defaultManifest(name: name), source: sidebarKind.template) {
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
        guard let item = selected, !item.isExample else { return }
        do {
            // The state on disk is the one before this save: keep it as a version before it is overwritten.
            let history = ShaderHistory(folder: item.url)
            if let old = library.read(item) { history.ensureCurrentIsSaved(source: old.source, manifest: old.manifest) }
            try library.write(item, source: source, manifest: manifestJSON)
            // Saves from the editor within a minute make one version, so typing does not fill the history.
            history.append(source: source, manifest: manifestJSON, actor: "App", kind: "save", note: trNow("saved in the editor", "im Editor gesichert"), coalesce: 60)
            lastStamp = library.stamp(of: item)
            dirty = false
            diskChanged = false
            refreshHistory()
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
            if movedManifest { parts.append(tr("manifest taken from the shader text", "Manifest aus dem Shadertext übernommen")) }
            if !added.isEmpty { parts.append(tr("turned on automatically: ", "automatisch eingeschaltet: ") + added.joined(separator: ", ")) }
            if !params.isEmpty { parts.append(tr("params not in the manifest, made 0…1 sliders: ", "Parameter nicht im Manifest, als Regler 0…1 angelegt: ") + params.joined(separator: ", ")) }
            note = parts.joined(separator: " · ")
            failureInManifest = false
            failure = renderer.setShader(source, manifest: manifest)
            if failure == nil {
                kind = manifest.kind
                if kind == .bar && visualizer.isOn { visualizer.exit() }
                costMap = nil; showCostMap = false; summaryState = .idle; findings = []
                var fresh = ParamControl.controls(for: manifest)
                if keepValues {
                    for i in fresh.indices {
                        guard let old = controls.first(where: { $0.id == fresh[i].id && $0.kind == fresh[i].kind }),
                              old.value.count == fresh[i].value.count else { continue }
                        fresh[i].value = fresh[i].kind == .float ? [min(max(old.value[0], fresh[i].min), fresh[i].max)] : old.value
                    }
                }
                runningManifest = manifest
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

    // MARK: analysis

    /// Times the preview tile by tile and shows what each part costs.
    func measureCostMap() {
        guard let renderer, costMapProgress == nil else { return }
        costMapProgress = 0
        Task { @MainActor [weak self] in
            let map = await renderer.measureCostMap { p in self?.costMapProgress = p }
            self?.costMapProgress = nil
            self?.costMap = map
            self?.showCostMap = map != nil
        }
    }

    /// Works out the findings (measured or counted) and has the built-in language model put them in words.
    func summarize() {
        guard !summaryState.isWorking else { return }
        summaryState = .working
        let uses = (try? ShaderManifest.parse(manifestJSON).uses) ?? []
        let facts = ShaderFacts.read(source, uses: uses)
        // Only the size and scale of the picture, not the frame rate and cost that renderInfo also holds.
        let resolution = renderInfo.split(separator: "·").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.contains("px") || $0.hasPrefix("scale") }.joined(separator: ", ")
        let list = PerformanceReport.findings(perf: perf, facts: facts, map: costMap, resolution: resolution)
        findings = list
        let name = selected?.name ?? "Shader"
        Task { @MainActor [weak self] in
            let outcome = await PerformanceSummary.write(name: name, findings: list)
            switch outcome {
            case .summary(let text): self?.summaryState = .summary(text)
            case .unavailable(let note): self?.summaryState = .unavailable(note)
            case .failed(let message): self?.summaryState = .failed(message)
            }
        }
    }

    /// CHROMA_ANALYSIS_TEST=1: once the shader runs, measures the cost map, writes the summary and prints both.
    func runAnalysisSelfTest() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard let self else { return }
            self.measureCostMap()
            while self.costMapProgress != nil { try? await Task.sleep(for: .milliseconds(100)) }
            if let map = self.costMap {
                let v = map.perMegapixel
                var text = "costmap \(map.cols)x\(map.rows) on \(map.pixelsWide)x\(map.pixelsHigh) px, ms/MP min %.2f median %.2f max %.2f\n"
                    .replacingOccurrences(of: "%.2f", with: "X")
                text = String(format: "costmap %dx%d on %dx%d px, ms per megapixel: min %.2f median %.2f max %.2f (hottest: %@)\n",
                              map.cols, map.rows, map.pixelsWide, map.pixelsHigh, v.min() ?? 0, map.median, v.max() ?? 0,
                              map.hottestIndex.map { map.regionName($0) } ?? "-")
                for r in 0..<map.rows {
                    text += (0..<map.cols).map { String(format: "%5.2f", v[r * map.cols + $0]) }.joined(separator: " ") + "\n"
                }
                fputs(text, stderr)
            } else {
                fputs("costmap: nothing measured\n", stderr)
            }
            self.summarize()
            while self.summaryState.isWorking { try? await Task.sleep(for: .milliseconds(100)) }
            fputs("perf: live \(self.perf.liveMs) ms, full clock \(String(describing: self.perf.fullClockMs)) ms, slowest \(self.perf.slowestMs) ms, fps \(self.perf.fps)\n", stderr)
            fputs("findings:\n" + self.findings.map { "  - " + $0 }.joined(separator: "\n") + "\n", stderr)
            switch self.summaryState {
            case .summary(let t): fputs("SUMMARY: \(t)\n", stderr)
            case .unavailable(let n): fputs("SUMMARY unavailable: \(n)\n", stderr)
            case .failed(let m): fputs("SUMMARY failed: \(m)\n", stderr)
            default: break
            }
        }
    }
}

extension ShaderStore {
    /// The parameters as the manifest defines them.
    var defaultControls: [ParamControl] { runningManifest.map { ParamControl.controls(for: $0) } ?? [] }

    var paramsAtDefault: Bool {
        let d = defaultControls
        return d.count == controls.count && zip(d, controls).allSatisfy { $0.id == $1.id && $0.value == $1.value }
    }

    /// Puts every parameter back to the default in the manifest.
    func resetParams() {
        let d = defaultControls
        if !d.isEmpty { controls = d }
    }
}

extension ShaderStore {
    /// Renames a shader's folder (its versions come along) and returns the new name.
    @discardableResult
    func renameShader(_ item: ShaderItem, to newName: String) throws -> String {
        let clean = newName.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-").trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty else { throw AgentError.message("The new name is empty.") }
        if clean == item.name { return clean }
        let target = item.url.deletingLastPathComponent().appendingPathComponent(clean, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: target.path) else { throw AgentError.message("There is already a shader called “\(clean)”.") }
        guard !item.isExample else { throw AgentError.readOnlyExample(item.name) }
        let wasOpen = item == selected
        if wasOpen && dirty { save() }
        try FileManager.default.moveItem(at: item.url, to: target)
        library.scan()
        if wasOpen, let moved = library.item(named: clean) { select(moved) }
        return clean
    }

    /// Moves a shader to the Trash (it can be taken back from there).
    func trashShader(_ item: ShaderItem) throws {
        guard !item.isExample else { throw AgentError.readOnlyExample(item.name) }
        let wasOpen = item == selected
        try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
        library.scan()
        if wasOpen, let first = library.items.first { select(first) }
    }
}

extension ShaderStore {
    /// An editable copy of a shader (an example, say) among your own shaders, opened in the app.
    @discardableResult
    func duplicateToOwn(_ item: ShaderItem) throws -> ShaderItem {
        guard let files = library.read(item) else { throw AgentError.message("Could not read “\(item.name)”.") }
        let copy = try library.create(name: tr("\(item.name) copy", "\(item.name) Kopie"), manifest: files.manifest, source: files.source)
        select(copy)
        return copy
    }
}

extension ShaderStore {
    /// The whole text of the file the editor shows.
    var currentFileText: String { editorFile == .shader ? source : manifestJSON }

    func copyCurrentFile() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(currentFileText, forType: .string)
    }

    /// Saves a PNG of the preview, in full size, where the user chooses.
    func saveSnapshot() {
        guard let renderer else { return }
        let name = selected?.name ?? "Shader"
        Task { @MainActor in
            guard let png = await renderer.capturePreview(maxWidth: .max) else { return }
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = "\(name).png"
            panel.directoryURL = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            if panel.runModal() == .OK, let url = panel.url { try? png.write(to: url) }
        }
    }

    func resetTilt() { player.tilt = .zero }
}

extension ShaderStore {
    /// Asks for an audio file and plays it as the sound the shaders hear.
    func chooseAudioFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.message = tr("Choose an audio file for the shaders to listen to", "Eine Audiodatei wählen, auf die die Shader hören")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        _ = try? playAudioFile(url)
    }

    @discardableResult
    func playAudioFile(_ url: URL) throws -> String {
        guard let player = renderer?.audio.filePlayer else { throw AgentError.message("The preview is not running.") }
        try player.load(url)
        audioSource = .file
        try player.play()
        audioFileName = player.name
        audioFilePlaying = player.isPlaying
        return player.name
    }

    func toggleAudioFile() {
        guard let player = renderer?.audio.filePlayer else { return }
        if player.isPlaying { player.pause() } else { try? player.play() }
        audioFilePlaying = player.isPlaying
    }

    func releaseOverrides() { audioOverrides = [:] }
}

extension ShaderStore {
    func toggleRecording() { isRecording ? stopRecording() : startRecording() }

    /// Starts recording the preview (and the sound) to a temporary file; stopping asks where to keep it.
    func startRecording() {
        guard let renderer, !isRecording, failure == nil, confirmSilentRecording() else { return }
        recordingSilent = audioSource == .testSignal
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("chroma-\(UUID().uuidString).mp4")
        guard renderer.startRecording(to: temp) else { return }
        recordingTemp = temp
        recordingStart = Date()
        isRecording = true
    }

    /// With the test signal on a recording has no sound, which is easy to miss (an agent may have switched it on):
    /// ask first. False when the user cancels.
    private func confirmSilentRecording() -> Bool {
        guard audioSource == .testSignal else { return true }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = tr("The recording would have no sound", "Die Aufnahme hätte keinen Ton")
        alert.informativeText = tr("The test signal is on. Switch to the system audio to record what you hear.",
                                   "Das Testsignal ist an. Wechsle auf den Systemton, um mitzunehmen, was du hörst.")
        alert.addButton(withTitle: tr("Use System Audio and Record", "Systemton nehmen und aufnehmen"))
        alert.addButton(withTitle: tr("Record Without Sound", "Ohne Ton aufnehmen"))
        alert.addButton(withTitle: tr("Cancel", "Abbrechen")).keyEquivalent = "\u{1b}"
        switch alert.runModal() {
        case .alertFirstButtonReturn: audioSource = .system; return true
        case .alertSecondButtonReturn: return true
        default: return false
        }
    }

    func stopRecording() {
        guard isRecording, let renderer else { return }
        let name = selected?.name ?? "Shader"
        renderer.stopRecording { [self] ok in
            isRecording = false
            guard let temp = recordingTemp else { return }
            recordingTemp = nil
            guard ok else { try? FileManager.default.removeItem(at: temp); return }
            let movies = (FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory)
                .appendingPathComponent("Chroma", isDirectory: true)
            try? FileManager.default.createDirectory(at: movies, withIntermediateDirectories: true)
            let stamp = DateFormatter()
            stamp.dateFormat = "yyyy-MM-dd HH.mm.ss"
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.mpeg4Movie]
            panel.directoryURL = movies
            panel.nameFieldStringValue = "\(name) \(stamp.string(from: Date())).mp4"
            if panel.runModal() == .OK, let url = panel.url {
                try? FileManager.default.removeItem(at: url)
                try? FileManager.default.moveItem(at: temp, to: url)
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } else {
                try? FileManager.default.removeItem(at: temp)
            }
        }
    }

    /// Records for a number of seconds straight to `url` (no questions asked): for agents and tests.
    func record(seconds: Double, to url: URL, resolution: RecordResolution = .current,
                codec: RecordCodec = .current) async -> Bool {
        guard let renderer, !isRecording, failure == nil,
              renderer.startRecording(to: url, resolution: resolution, codec: codec) else { return false }
        isRecording = true
        recordingSilent = audioSource == .testSignal
        recordingStart = Date()
        try? await Task.sleep(for: .seconds(seconds))
        return await withCheckedContinuation { c in
            renderer.stopRecording { ok in
                self.isRecording = false
                c.resume(returning: ok)
            }
        }
    }
}
