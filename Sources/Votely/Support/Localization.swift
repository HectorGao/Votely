import Foundation
import Observation
import VotelyCore

enum LanguageChoice: String, CaseIterable {
    case system, english = "en", chinese = "zh-Hans"

    static let preferenceKey = "interfaceLanguage"

    func resolve(preferred: [String] = Locale.preferredLanguages) -> DisplayLanguage {
        DisplayLanguage(rawValue: rawValue) ?? .preferred(in: preferred)
    }

    @MainActor var title: String {
        switch self {
        case .system: L("跟随系统")
        case .english: "English"
        case .chinese: "简体中文"
        }
    }
}

/// SwiftUI tracks reads of this object even inside labels and formatters.
/// Explicit bundle selection also covers AppKit panels, menus and notifications
/// without changing AppleLanguages or restarting an active session.
@MainActor @Observable
final class AppLanguage {
    static let shared = AppLanguage()
    private let english = Bundle.main.url(forResource: "en", withExtension: "lproj").flatMap(Bundle.init(url:))
    private(set) var choice = LanguageChoice.system
    private(set) var current = LanguageChoice.system.resolve()
    var locale: Locale { Locale(identifier: current == .english ? "en_US" : "zh_Hans_CN") }

    func select(_ choice: LanguageChoice) {
        self.choice = choice
        current = choice.resolve()
    }

    func text(_ key: String) -> String {
        guard current == .english else { return key }
        return english?.localizedString(forKey: key, value: key, table: nil) ?? key
    }
}

/// Source keys are Simplified Chinese. Pass only interface strings as keys.
/// User text and numbers belong in arguments so they are always verbatim.
@MainActor func L(_ key: String, _ arguments: CVarArg...) -> String {
    let format = AppLanguage.shared.text(key)
    return arguments.isEmpty ? format : String(format: format, arguments: arguments)
}

extension SpeechIssue {
    @MainActor var message: String {
        let text = L(reason)
        if let task { return L("第 %ld 件事，%@", task, text) }
        return keptTime ? L("%@，原时间已保留。", text) : text
    }
}

/// An open editor or tour can outlive the language it was opened in.
/// Keep validation details until the view asks for the current wording.
enum EntryIssue {
    case notice(String)
    case speech(SpeechIssue)
    case kept(Int)
    indirect case row(Int, EntryIssue)

    @MainActor var message: String {
        switch self {
        case .notice(let key): L(key)
        case .speech(let problem): problem.message
        case .kept(let count): L("已保留 %ld 张有变化的便签。", count)
        case .row(let index, let problem): L("第 %ld 张，%@", index, problem.message)
        }
    }
}
