import Foundation

/// The interface language is independent of the dictated text and the
/// calendar used for scheduling. Neither is inferred from a note's contents.
public enum DisplayLanguage: String, Sendable {
    case chinese = "zh-Hans"
    case english = "en"

    public static func preferred(in languages: [String]) -> Self {
        for identifier in languages {
            switch Locale(identifier: identifier).language.languageCode?.identifier {
            case "zh": return .chinese
            case "en": return .english
            default: continue
            }
        }
        return .english
    }
}
