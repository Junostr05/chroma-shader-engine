import Foundation

/// The Chroma documentation agents get, one per shader kind: the built-in text unless the user pasted a newer one in
/// the settings.
@MainActor
enum ChromaDocs {
    private static func url(_ kind: ShaderKind) -> URL {
        MCPService.supportFolder.appendingPathComponent(kind == .player ? "chroma-docs.md" : "chroma-docs-bar.md")
    }

    static func builtIn(_ kind: ShaderKind) -> String { kind == .player ? ChromaSpec.text : ChromaBarSpec.text }

    static func custom(_ kind: ShaderKind) -> String? {
        guard let t = try? String(contentsOf: url(kind), encoding: .utf8), !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return t
    }
    static func current(_ kind: ShaderKind) -> String { custom(kind) ?? builtIn(kind) }
    static func isCustom(_ kind: ShaderKind) -> Bool { custom(kind) != nil }
    static func updatedAt(_ kind: ShaderKind) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url(kind).path))?[.modificationDate] as? Date
    }

    static func save(_ text: String, _ kind: ShaderKind) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == builtIn(kind).trimmingCharacters(in: .whitespacesAndNewlines) { resetToBuiltIn(kind); return }
        try? FileManager.default.createDirectory(at: MCPService.supportFolder, withIntermediateDirectories: true)
        try? text.write(to: url(kind), atomically: true, encoding: .utf8)
    }

    static func resetToBuiltIn(_ kind: ShaderKind) { try? FileManager.default.removeItem(at: url(kind)) }
}

/// The user's own wishes for every shader (taste, rules, habits), in free text. Agents get it ahead of the documentation:
/// a client that cuts long instructions off keeps it.
@MainActor
enum ChromaPreferences {
    private static var url: URL { MCPService.supportFolder.appendingPathComponent("preferences.md") }

    static var current: String { (try? String(contentsOf: url, encoding: .utf8)) ?? "" }

    static func save(_ text: String) {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { try? FileManager.default.removeItem(at: url); return }
        try? FileManager.default.createDirectory(at: MCPService.supportFolder, withIntermediateDirectories: true)
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// The preferences as a section of what agents read; empty when there are none.
    static var section: String {
        let t = current.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return "" }
        return "# The user's personal preferences\n\nThe user wrote these in the app. Follow them for every shader you make or change, "
            + "unless the user says otherwise in the conversation or they would break the shader contract.\n\n" + t
    }
}
