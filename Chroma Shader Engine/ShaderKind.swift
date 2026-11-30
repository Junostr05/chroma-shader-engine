import Foundation

/// The kinds of Chroma shader the app knows. The manifest's `kind` says which; everything that differs between them
/// (compiler rules, preview, inspector, documentation) follows it.
nonisolated enum ShaderKind: String, CaseIterable, Identifiable {
    /// The full screen player shader: `fn chroma`. No `kind` in the manifest.
    case player
    /// The tab bar shader: `behind`, `glass`, `front`.
    case bar

    var id: String { rawValue }

    @MainActor var name: String {
        switch self {
        case .player: tr("Player", "Player")
        case .bar: tr("Tab Bar", "Tab-Leiste")
        }
    }

    /// The kind a manifest says it is, readable even when the manifest has mistakes elsewhere.
    static func of(manifestJSON: String) -> ShaderKind {
        let object = (try? JSONSerialization.jsonObject(with: Data(manifestJSON.utf8))) as? [String: Any]
        return (object?["kind"] as? String) == "bar" ? .bar : .player
    }

    func defaultManifest(name: String) -> String {
        let clean = name.replacingOccurrences(of: "\"", with: "")
        switch self {
        case .player: return "{ \"contract\": 1, \"name\": \"\(clean)\", \"uses\": [] }\n"
        case .bar: return "{ \"contract\": 1, \"kind\": \"bar\", \"name\": \"\(clean)\", \"layers\": [\"behind\"] }\n"
        }
    }

    var template: String {
        switch self {
        case .player: ShaderLibrary.template
        case .bar: """
            // A new tab bar shader: `behind` draws under the glass. Colours are premultiplied: alpha is coverage.
            fn behind(uv: vec2f) -> vec4f {
                var d = chromaBarSdf(uv, CHROMA_BAR_CAPSULE);
                for (var i = 0; i < CHROMA_BAR_ISLANDS; i++) {
                    let id = chromaBarIsland(i);
                    if (id < 0) { break; }
                    d = min(d, chromaBarSdf(uv, id));
                }
                let glow = select(exp(-d / 8.0), 1.0, d < 0.0) * (0.4 + 0.6 * frame.level);
                return vec4f(frame.color0.rgb * glow, 0.4 * glow);
            }

            """
        }
    }
}

/// A tab bar shader's three functions, in the order they are drawn.
nonisolated enum BarLayer: String, CaseIterable, Identifiable {
    case behind, glass, front

    var id: String { rawValue }
    var index: Int32 { Int32(BarLayer.allCases.firstIndex(of: self)!) }
}
