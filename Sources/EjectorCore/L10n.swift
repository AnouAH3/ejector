import Foundation

/// Minimal two-language string lookup.
///
/// The UI is small enough that a `.strings` bundle would add ceremony without
/// benefit, and `--lang` must also be able to force a language when the app
/// renders screenshots. `zh` is always the primary string, `en` the translation.
public enum L10n {
    public enum Language: String, Codable {
        case zh
        case en

        public static func system(preferred: [String] = Locale.preferredLanguages) -> Language {
            let first = preferred.first ?? "en"
            return first.hasPrefix("zh") ? .zh : .en
        }
    }

    public static var language: Language = .system()

    public static func t(_ zh: String, _ en: String) -> String {
        language == .zh ? zh : en
    }

    /// Resolution order: `--lang zh|en`, `--lang=zh|en`, `EJECTOR_LANG`, system locale.
    public static func resolveCommandLine(_ arguments: [String] = CommandLine.arguments) {
        if let index = arguments.firstIndex(of: "--lang"), index + 1 < arguments.count,
           let language = Language(rawValue: arguments[index + 1].lowercased()) {
            self.language = language
            return
        }
        if let argument = arguments.first(where: { $0.hasPrefix("--lang=") }) {
            let value = String(argument.dropFirst("--lang=".count)).lowercased()
            if let language = Language(rawValue: value) {
                self.language = language
                return
            }
        }
        if let value = ProcessInfo.processInfo.environment["EJECTOR_LANG"],
           let language = Language(rawValue: value.lowercased()) {
            self.language = language
            return
        }
        language = .system()
    }
}
