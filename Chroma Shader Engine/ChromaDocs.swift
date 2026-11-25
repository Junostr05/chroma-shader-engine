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
