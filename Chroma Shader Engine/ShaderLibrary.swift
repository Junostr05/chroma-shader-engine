import Foundation
import Observation

struct ShaderItem: Identifiable, Hashable {
    var name: String                 // the folder's name
    var url: URL
    /// For an example that comes with the app: where its two files are (inside the app, read-only).
    var fixedSource: URL?
    var fixedManifest: URL?
    /// What its manifest says it is.
    var kind = ShaderKind.player
    var id: String { isExample ? "example:" + name : name }
    var sourceURL: URL { fixedSource ?? url.appendingPathComponent("shader.wgsl") }
    var manifestURL: URL { fixedManifest ?? url.appendingPathComponent("manifest.json") }
    /// One of the shaders that come with the app (listed apart from your own, and not editable).
    var isExample: Bool { fixedSource != nil }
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
        removeSeededCopies()
    }

    /// Older versions copied the built-in shaders into the folder. Now they come with the app, so a copy that was never
    /// changed is moved to the Trash (once): a copy you edited stays, as your own shader.
    private func removeSeededCopies() {
        let key = "examplesBundled"
        guard !UserDefaults.standard.bool(forKey: key), !Examples.all.isEmpty else { return }
        func plain(_ manifest: String) -> NSDictionary? {
            guard let d = manifest.data(using: .utf8),
                  var o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return nil }
            o["name"] = nil
            return o as NSDictionary
        }
        for e in Examples.all {
            let name = Self.folderName(for: e)
            for candidate in Set([name, name.replacingOccurrences(of: " (by JSTR)", with: "")]) {
                guard let item = items.first(where: { !$0.isExample && $0.name == candidate }), let files = read(item),
                      files.source == e.source, plain(files.manifest) == plain(e.manifest) else { continue }
                try? FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
            }
        }
        UserDefaults.standard.set(true, forKey: key)
        scan()
    }

    /// Looks at the folder again; true when the list changed.
    @discardableResult
    func scan() -> Bool {
        let urls = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        let own = urls.filter {
            (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                && FileManager.default.fileExists(atPath: $0.appendingPathComponent("shader.wgsl").path)
        }
        .map { ShaderItem(name: $0.lastPathComponent, url: $0, kind: Self.kind(at: $0.appendingPathComponent("manifest.json"))) }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        // Your own shaders first, then the examples that come with the app.
        let examples = Examples.all.map {
            ShaderItem(name: Self.folderName(for: $0), url: $0.sourceURL.deletingLastPathComponent(),
                       fixedSource: $0.sourceURL, fixedManifest: $0.manifestURL, kind: ShaderKind.of(manifestJSON: $0.manifest))
        }
        let found = own + examples
        let changed = found != items
        if changed { items = found }
        return changed
    }

    private static func kind(at manifest: URL) -> ShaderKind {
        (try? String(contentsOf: manifest, encoding: .utf8)).map { ShaderKind.of(manifestJSON: $0) } ?? .player
    }

    /// Your own shaders, and the examples that come with the app.
    var ownItems: [ShaderItem] { items.filter { !$0.isExample } }
    var exampleItems: [ShaderItem] { items.filter { $0.isExample } }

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
        guard !item.isExample else { throw AgentError.readOnlyExample(item.name) }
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
