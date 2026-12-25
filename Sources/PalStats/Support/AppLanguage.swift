import Foundation
import Combine
import os

final class AppLanguage: ObservableObject {
    enum Choice: String { case system, chinese = "zh-Hans", english = "en" }
    static let shared = AppLanguage()
    private static let key = "interfaceLanguage"
    private let defaults: UserDefaults
    private let systemLanguage: String
    private let selected: OSAllocatedUnfairLock<Choice>
    let objectWillChange = ObservableObjectPublisher()

    init(defaults: UserDefaults = .standard, preferences: [String] = Locale.preferredLanguages) {
        self.defaults = defaults
        systemLanguage = Self.resolve(preferences)
        let saved = defaults.string(forKey: Self.key).flatMap(Choice.init(rawValue:)) ?? .system
        selected = OSAllocatedUnfairLock(initialState: saved)
    }

    var choice: Choice { selected.withLock { $0 } }
    var identifier: String {
        let value = choice
        return value == .system ? systemLanguage : value.rawValue
    }
    static var current: String { shared.identifier }
    static var isChinese: Bool { current == "zh-Hans" }

    @MainActor func select(_ value: Choice) {
        guard choice != value else { return }
        objectWillChange.send()
        selected.withLock { $0 = value }
        if value == .system { defaults.removeObject(forKey: Self.key) }
        else { defaults.set(value.rawValue, forKey: Self.key) }
    }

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
