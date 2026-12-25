import Foundation

enum AppLanguage {
    // macOS resolves per-app language overrides before the system preference list.
    static let current = resolve(Locale.preferredLanguages)
    static let isChinese = current == "zh-Hans"

    static func resolve(_ preferences: [String]) -> String {
        let supported = ["en", "zh-Hans"]
        let normalized = preferences.map { language in
            Locale(identifier: language).language.languageCode?.identifier == "zh" ? "zh-Hans" : language
        }
        return Bundle.preferredLocalizations(from: supported, forPreferences: normalized).first ?? "en"
    }
}

/// Select before formatting, including on the background sampling queue.
func L(_ chinese: @autoclosure () -> String, _ english: @autoclosure () -> String) -> String {
    AppLanguage.isChinese ? chinese() : english()
}
