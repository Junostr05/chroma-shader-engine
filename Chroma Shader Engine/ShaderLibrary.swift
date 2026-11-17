import Foundation
import Observation

struct ShaderItem: Identifiable, Hashable {
    var name: String                 // the folder's name
    var url: URL
    var id: String { name }
    var sourceURL: URL { url.appendingPathComponent("shader.wgsl") }
    var manifestURL: URL { url.appendingPathComponent("manifest.json") }
}

/// The shaders in ~/Library/Application Support/Chroma Shader Engine/Shaders: one folder each, with
/// shader.wgsl and manifest.json. The first run fills it with the built-in examples.
@MainActor @Observable
final class ShaderLibrary {
    let root: URL
    private(set) var items: [ShaderItem] = []

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        root = base.appendingPathComponent("Chroma Shader Engine/Shaders", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        scan()
        seedBuiltIns()
    }

    /// Puts the built-in shaders in the folder. Each one is put there once: a shader that was removed on purpose stays
    /// removed, and a new built-in shows up the next time the app starts.
    private func seedBuiltIns() {
        let key = "seededShaders"
        var seeded = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        if UserDefaults.standard.stringArray(forKey: key) == nil, !items.isEmpty {
            // A folder that was filled before this list existed: what was built in then counts as put there.
            seeded = ["Breath", "Ripples", "Counters", "Now Playing", "Player Glow"]
        }
        for e in Examples.all {
            let name = Self.folderName(for: e)
            guard !seeded.contains(name) else { continue }
            if item(named: name) == nil { _ = try? create(name: name, manifest: e.manifest, source: e.source) }
            seeded.insert(name)
        }
        UserDefaults.standard.set(Array(seeded), forKey: key)
        scan()
    }

    /// Looks at the folder again; true when the list changed.
    @discardableResult
    func scan() -> Bool {
        let urls = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        let found = urls.filter {
            (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                && FileManager.default.fileExists(atPath: $0.appendingPathComponent("shader.wgsl").path)
        }
        .map { ShaderItem(name: $0.lastPathComponent, url: $0) }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let changed = found != items
        if changed { items = found }
        return changed
    }

    func item(named name: String) -> ShaderItem? { items.first { $0.name == name } }

    /// The newest modification time of the item's two files.
    func stamp(of item: ShaderItem) -> Date {
        [item.sourceURL, item.manifestURL].compactMap {
            try? FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date
        }.max() ?? .distantPast
    }

    func read(_ item: ShaderItem) -> (source: String, manifest: String)? {
        guard let s = try? String(contentsOf: item.sourceURL, encoding: .utf8) else { return nil }
        let m = (try? String(contentsOf: item.manifestURL, encoding: .utf8)) ?? Self.defaultManifest(name: item.name)
        return (s, m)
    }

    func write(_ item: ShaderItem, source: String, manifest: String) throws {
        try source.write(to: item.sourceURL, atomically: true, encoding: .utf8)
        try manifest.write(to: item.manifestURL, atomically: true, encoding: .utf8)
    }

    /// A new shader folder; the name is made unique when it is taken.
    @discardableResult
    func create(name: String, manifest: String? = nil, source: String? = nil) throws -> ShaderItem {
        var clean = name.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
        if clean.trimmingCharacters(in: .whitespaces).isEmpty { clean = "Shader" }
        var unique = clean
        var n = 2
        while FileManager.default.fileExists(atPath: root.appendingPathComponent(unique).path) {
            unique = "\(clean) \(n)"; n += 1
        }
        let url = root.appendingPathComponent(unique, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let item = ShaderItem(name: unique, url: url)
        try write(item, source: source ?? Self.template, manifest: manifest ?? Self.defaultManifest(name: String(unique.prefix(40))))
        scan()
        return item
    }

    static func folderName(for e: ShaderExample) -> String {
        (try? ShaderManifest.parse(e.manifest))?.name ?? e.name
    }

    static func defaultManifest(name: String) -> String {
        "{ \"contract\": 1, \"name\": \"\(name.replacingOccurrences(of: "\"", with: ""))\", \"uses\": [] }\n"
    }

    static let template = """
    // A new shader: called once per pixel, uv is 0..1 across the drawn area, y up.
    fn chroma(uv: vec2f) -> vec4f {
        let p = chromaPoint(uv);
        let ring = abs(length(p) - frame.focusRadius * (0.8 + 0.3 * frame.bass));
        let glow = exp(-ring * 14.0);
        let colour = mix(frame.color2.rgb * 0.4, frame.color0.rgb, glow);
        return vec4f(colour, 1.0);
    }

    """
}
