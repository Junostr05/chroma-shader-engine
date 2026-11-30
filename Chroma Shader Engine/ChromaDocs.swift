import Foundation

/// The Chroma documentation agents get. The built-in text (ChromaSpec) unless the user pasted a newer one in the settings.
@MainActor
enum ChromaDocs {
    private static var url: URL { MCPService.supportFolder.appendingPathComponent("chroma-docs.md") }

    static var custom: String? {
        guard let t = try? String(contentsOf: url, encoding: .utf8), !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return t
    }
    static var current: String { custom ?? ChromaSpec.text }
    static var isCustom: Bool { custom != nil }
    static var updatedAt: Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    static func save(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == ChromaSpec.text.trimmingCharacters(in: .whitespacesAndNewlines) { resetToBuiltIn(); return }
        try? FileManager.default.createDirectory(at: MCPService.supportFolder, withIntermediateDirectories: true)
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }

    static func resetToBuiltIn() { try? FileManager.default.removeItem(at: url) }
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
