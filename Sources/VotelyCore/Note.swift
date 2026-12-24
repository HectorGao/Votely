import Foundation
import CoreGraphics

public struct Schedule: Equatable, Codable, Sendable {
    public var reminder: Date? {
        didSet {
            if reminder != oldValue { leadMinutes = nil; regularReminder = nil }
            if reminder == nil { repetition = nil }
        }
    }
    public var repetition: RepeatRule?
    /// Snoozing only affects one occurrence. The next one uses the regular clock.
    public var regularReminder: Date?
    /// Offset from the spoken boundary or event to the earlier reminder.
    public var leadMinutes: Int?
    /// For an all-day deadline this is midnight at the start of the following day.
    public var deadline: Date?
    public var allDay: Bool

    public init(reminder: Date? = nil, deadline: Date? = nil, allDay: Bool = false) {
        self.reminder = reminder
        self.deadline = deadline
        self.allDay = deadline != nil && allDay
    }

    public var anchor: Date? { deadline ?? reminder }
    public var displayedDeadline: Date? { deadline?.addingTimeInterval(allDay ? -1 : 0) }
    public var firstEvent: Date? { [reminder, deadline].compactMap { $0 }.min() }
    public func overdue(at now: Date) -> Bool { deadline.map { $0 <= now } ?? false }
    public func alertDue(at now: Date) -> Bool { reminder.map { $0 <= now } ?? false }

    public enum Urgency: Int, Sendable {
        case none, distant, today, soon, expired
    }

    public func urgency(at now: Date) -> Urgency {
        guard let anchor else { return .none }
        if overdue(at: now) { return .expired }
        switch anchor.timeIntervalSince(now) {
        case ...3600: return .soon
        case ...86400: return .today
        default: return .distant
        }
    }

    /// The ink next to the deadline is always about the deadline. The edge
    /// also signals a nearer alarm, including a reminder with no deadline.
    public func signal(at now: Date) -> Urgency {
        if overdue(at: now) { return .expired }
        if let reminder, reminder <= now { return deadline == nil ? .expired : urgency(at: now) }
        guard let firstEvent else { return .none }
        return firstEvent.timeIntervalSince(now) <= 3600 ? .soon
             : firstEvent.timeIntervalSince(now) <= 86400 ? .today : .distant
    }

    public func status(at now: Date, language: DisplayLanguage = .chinese) -> String? {
        guard let anchor else { return nil }
        let seconds = anchor.timeIntervalSince(now)
        if seconds <= 0 {
            if deadline == nil { return language == .english ? "Reminder due" : "提醒时间已到" }
            if seconds > -60 { return language == .english ? "Due now" : "现在截止" }
            let late = Self.distance(-seconds, roundingUp: false, language: language)
            return language == .english ? "\(late) overdue" : "已逾期 " + late
        }
        let left = Self.distance(seconds, language: language)
        return language == .english ? "\(left) left" : "还剩 " + left
    }

    public static func distance(_ seconds: TimeInterval, roundingUp: Bool = true,
                                language: DisplayLanguage = .chinese) -> String {
        let minutes = max(1, Int((seconds / 60).rounded(roundingUp ? .up : .down)))
        let en = language == .english
        if minutes < 60 { return "\(minutes)" + (en ? "m" : " 分钟") }
        let hours = minutes / 60
        let hour = en ? "h" : " 小时"
        if hours >= 24 {
            return "\(hours / 24)" + (en ? "d" : " 天") + (hours % 24 > 0 ? " \(hours % 24)" + hour : "")
        }
        return "\(hours)" + hour + (minutes % 60 > 0 ? " \(minutes % 60)" + (en ? "m" : " 分") : "")
    }
}

public struct Note: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var text: String
    public var original: String?
    public var isMarked: Bool
    public var schedule: Schedule
    public var choices: [TimeChoice] = []
    public var pendingReason: String?
    public var position: CGPoint
    // isFloating is the manual pin saved by earlier versions. A desktop
    // exception only applies while the global pin is on.
    public var isFloating = false
    var desktopOnly: Bool?
    public var hasOwnLevel: Bool { isFloating || desktopOnly == true }
    public func isOnTop(allPinned: Bool) -> Bool {
        isFloating || (allPinned && desktopOnly != true)
    }
    public var group: UUID?
    public var stackOrder: Int?
    /// A loose sheet remembers its former stack until deliberately regrouped.
    public var spreadID: UUID?
    public var acknowledgedReminder: Date?
    /// An edited example becomes a regular, user-owned note.
    public var example: Int?
    public var nextOccurrenceID: UUID?
    public var archivedAt: Date?
    public enum Closure: String, Codable, Sendable { case completed, shelved }
    public var closedAs: Closure?
    public let createdAt: Date
    public var isTask: Bool { isMarked || schedule.anchor != nil }
    public var active: Bool { archivedAt == nil }
    /// In 0.1 the same timestamp backed “完成” on a task and “收起” on an idea.
    public var isCompleted: Bool { !active && (closedAs.map { $0 == .completed } ?? isTask) }
    public var title: String { String(text.prefix { !$0.isNewline }) }
    public var groupKey: UUID { hasOwnLevel ? id : (group ?? id) }
    public func needsPrompt(at now: Date) -> Bool {
        guard active, let fire = schedule.reminder, fire <= now else { return false }
        return acknowledgedReminder != fire
    }

    /// The small portion visible in a stack has room for just one time.
    /// Show the first actionable event until the reminder is acknowledged.
    public func showsReminderOnEdge(at now: Date) -> Bool {
        guard let fire = schedule.reminder else { return false }
        guard let deadline = schedule.deadline else { return true }
        return fire < deadline && deadline > now && (fire > now || needsPrompt(at: now))
    }

    public func edgeSignal(at now: Date) -> Schedule.Urgency {
        if needsPrompt(at: now) { return .expired }
        return schedule.signal(at: now)
    }

    public init(id: UUID = UUID(), text: String, original: String? = nil, marked: Bool = false,
                schedule: Schedule = Schedule(), position: CGPoint = .zero, now: Date = Date()) {
        self.id = id
        self.text = text
        self.original = original
        self.isMarked = marked
        self.schedule = schedule
        self.position = position
        self.createdAt = now
    }

    public enum Section: String, CaseIterable, Sendable {
        case attention = "现在", today = "今天", later = "稍后", tasks = "待办", ideas = "随手记"
    }

    public func section(at now: Date, calendar: Calendar = .current) -> Section {
        if schedule.overdue(at: now) || schedule.alertDue(at: now) { return .attention }
        let times = [schedule.displayedDeadline, schedule.reminder].compactMap { $0 }
        if times.contains(where: { calendar.isDate($0, inSameDayAs: now) }) { return .today }
        if !times.isEmpty { return .later }
        return isTask ? .tasks : .ideas
    }
}

public struct Draft: Equatable, Codable, Sendable {
    /// nil targets the one new-note draft. Existing drafts always belong to a fixed note.
    public let target: UUID?
    public var text: String
    public var marked: Bool
    public var customSchedule: Schedule?
    public var sourceText: String?
    public var splitRows: [String]?
    public var reference: Date
    public var key: String { target?.uuidString ?? "new" }

    public init(note: Note? = nil, now: Date = Date()) {
        target = note?.id
        text = note?.text ?? ""
        marked = note?.isMarked ?? false
        customSchedule = note?.schedule
        reference = now
    }
}
