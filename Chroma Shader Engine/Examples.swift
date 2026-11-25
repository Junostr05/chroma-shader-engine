import Foundation

/// A shader that comes with the app: the files live in the app's `Examples` folder (inside the build), apart from the
/// shaders you make yourself.
struct ShaderExample: Identifiable {
    var name: String
    var manifest: String
    var source: String
    var sourceURL: URL
    var manifestURL: URL
    var id: String { name }
}

enum Examples {
    /// Every `<name>.example.wgsl` with its `<name>.example.json` found in the app's resources, by name.
    static let all: [ShaderExample] = load()

    private static func load() -> [ShaderExample] {
        guard let root = Bundle.main.resourceURL,
              let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return [] }
        var found: [ShaderExample] = []
        for case let url as URL in walker where url.lastPathComponent.hasSuffix(".example.wgsl") {
            let manifestURL = url.deletingLastPathComponent()
                .appendingPathComponent(url.lastPathComponent.replacingOccurrences(of: ".example.wgsl", with: ".example.json"))
            guard let source = try? String(contentsOf: url, encoding: .utf8),
                  let manifest = try? String(contentsOf: manifestURL, encoding: .utf8) else { continue }
            let name = (try? ShaderManifest.parse(manifest))?.name
                ?? url.lastPathComponent.replacingOccurrences(of: ".example.wgsl", with: "")
            found.append(ShaderExample(name: name, manifest: manifest, source: source, sourceURL: url, manifestURL: manifestURL))
        }
        return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
