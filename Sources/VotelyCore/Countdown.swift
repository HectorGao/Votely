import Foundation

/// One scale for every sheet. Newly created notes with a few minutes left
/// should already look different from notes due next week.
public struct Countdown: Equatable, Sendable {
    public let event: Date
    public let isReminder: Bool
    public let seconds: TimeInterval

    public init?(note: Note, at now: Date) {
        isReminder = note.showsReminderOnEdge(at: now)
        guard let date = isReminder ? note.schedule.reminder : note.schedule.deadline else { return nil }
        event = date
        seconds = date.timeIntervalSince(now)
    }

    public var fraction: Double { Self.fraction(remaining: seconds) }

    /// The last hour gets a third of the track. The last minute still has
    /// room to move. Beyond a week approach a full track without a hard cap.
    public static func fraction(remaining seconds: TimeInterval) -> Double {
        switch seconds {
        case ...0: return 0
        case ...60: return 0.04 * seconds / 60
        case ...600: return 0.04 + 0.10 * (seconds - 60) / 540
        case ...3600: return 0.14 + 0.18 * (seconds - 600) / 3000
        case ...86400: return 0.32 + 0.32 * log(seconds / 3600) / log(24.0)
        case ...604800: return 0.64 + 0.30 * log(seconds / 86400) / log(7.0)
        default: return 1 - 0.06 * 604800 / seconds
        }
    }

    public var label: String { label(in: .chinese) }

    public func label(in language: DisplayLanguage) -> String {
        if seconds <= 0 {
            if language == .english { return isReminder || seconds > -60 ? "Due" : "Overdue" }
            return isReminder ? "已到点" : seconds > -60 ? "已截止" : "已逾期"
        }
        if seconds < 60 { return "\(Int(ceil(seconds)))" + (language == .english ? "s" : " 秒") }
        return Schedule.distance(seconds, language: language)
    }
}
