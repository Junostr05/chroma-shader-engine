import Foundation
import Observation

/// The language of the app's own texts: English (the default) or German. Views that call `tr` while they build their body
/// are refreshed when it changes.
@MainActor @Observable
final class Lang {
    static let shared = Lang()
    static let key = "appLanguage"
    static let chosenKey = "languageChosen"

    /// "en" or "de".
    var code: String {
        didSet { UserDefaults.standard.set(code, forKey: Self.key) }
    }

    var isGerman: Bool { code == "de" }
    var isChosen: Bool { UserDefaults.standard.bool(forKey: Self.chosenKey) }

    private init() {
        code = UserDefaults.standard.string(forKey: Self.key) ?? "en"
    }

    func choose(_ code: String) {
        self.code = code
        UserDefaults.standard.set(true, forKey: Self.chosenKey)
    }
}

/// The text in the language in use: `tr("Save", "Sichern")`.
@MainActor
func tr(_ english: String, _ german: String) -> String {
    Lang.shared.code == "de" ? german : english
}

/// Like `tr`, for code that is not on the main actor (it does not refresh views, so it is for text that is stored).
nonisolated func trNow(_ english: String, _ german: String) -> String {
    (UserDefaults.standard.string(forKey: "appLanguage") ?? "en") == "de" ? german : english
}

/// What to show for the name of whoever made a version.
@MainActor
func actorLabel(_ actor: String) -> String {
    actor == "Vorher" ? tr("Before", "Vorher") : actor
}
