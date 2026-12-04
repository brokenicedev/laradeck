// The app uses `tr("English text")` from DeckKit's DeckLocalization. English is the source key;
// Italian lives in ItalianStrings.swift and is registered at launch.
@_exported import DeckLocalization
import Foundation

enum AppLocalization {
    static let languageKey = "language"

    static var savedLanguage: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: languageKey) ?? "") ?? .english
    }

    static func start() {
        Localization.register(italianStrings, for: .italian)
        Localization.language = savedLanguage
    }
}