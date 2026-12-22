import Foundation

public struct Reminder: Equatable, Codable, Sendable {
    public static let prefix = "votely.note."
    public let id: UUID
    public let fire: Date
    public let text: String
    public let deadline: Date?
    public let repetition: RepeatRule?
    public let regular: Date?
    public private(set) var pattern: DateComponents?
    public private(set) var delivery: Date?
    private var slot: String?
    public var identifier: String { Self.prefix + id.uuidString + (slot ?? "") }
    public var lateIfSnoozed: Bool {
        guard let deadline else { return false }
        return deadline > fire && deadline < fire.addingTimeInterval(600)
    }

    public init?(_ note: Note) {
        guard note.active, let time = note.schedule.reminder else { return nil }
        id = note.id
        fire = time
        text = String(note.text.prefix(200))
        deadline = note.schedule.deadline
        repetition = note.schedule.repetition
        regular = note.schedule.regularReminder
    }

    public static func upcoming(in board: Board, now: Date) -> [Self] {
        board.active.compactMap(Reminder.init).flatMap { $0.requests(at: now) }
            .sorted { ($0.delivery ?? $0.fire) < ($1.delivery ?? $1.fire) }
    }

    /// A calendar trigger can outlive the app. When a notification launches
    /// the app, its archived payload may still contain the original fire date
    /// while the board has already advanced to the date of delivery.
    public func matches(_ current: Self, deliveredAt date: Date, calendar: Calendar = .current) -> Bool {
        guard id == current.id, repetition == current.repetition else { return false }
        if fire == current.fire { return true }
        guard let repetition, slot != ".snooze", current.regular == nil,
              let expected = repetition.next(after: calendar.startOfDay(for: date).addingTimeInterval(-1),
                                              matching: regular ?? fire, calendar: calendar) else { return false }
        return expected >= (regular ?? fire).roundedToSecond
            && expected == current.fire.roundedToSecond
            && calendar.isDate(expected, inSameDayAs: date)
            && (delivery == nil || delivery == expected)
            && (pattern?.weekday == nil || pattern?.weekday == calendar.component(.weekday, from: date))
    }

    public func requests(at now: Date, calendar: Calendar = .current) -> [Self] {
        guard let repetition else { return fire > now ? [self] : [] }
        let start = regular ?? fire
        var entries: [Self] = []
        if regular != nil && fire > now {
            var snooze = self
            snooze.slot = ".snooze"
            entries.append(snooze)
        }
        let patterns = repetition.patterns(for: start, calendar: calendar)
        for clock in patterns {
            guard let next = calendar.nextDate(after: now, matching: clock, matchingPolicy: .nextTime) else { continue }
            var entry = self
            let suffix = ".repeat.\(clock.weekday ?? 0)"
            if next >= start.roundedToSecond {
                entry.slot = suffix
                entry.pattern = clock
                entries.append(entry)
            } else {
                // Calendar triggers cannot be given a future start boundary.
                // Queue dated requests until the rule can be armed without an
                // early alert. App launch, wake and day changes re-evaluate it.
                var cursor = start.roundedToSecond.addingTimeInterval(-1)
                for index in 0..<(patterns.count == 1 ? 8 : 2) {
                    guard let date = calendar.nextDate(after: cursor, matching: clock, matchingPolicy: .nextTime) else { break }
                    entry.slot = suffix + ".\(index)"
                    entry.delivery = date
                    entries.append(entry)
                    cursor = date
                }
            }
        }
        return entries
    }
}

private extension Date {
    var roundedToSecond: Date { Date(timeIntervalSinceReferenceDate: timeIntervalSinceReferenceDate.rounded(.down)) }
}

/// Each calendar slot and snoozed occurrence has a stable request identifier.
public struct ReminderPlan {
    public let remove: [String]
    public let schedule: [Reminder]

    public init(desired: [Reminder], pending: [String: Reminder]) {
        let keep = Set(desired.map(\.identifier))
        remove = pending.keys.filter { $0.hasPrefix(Reminder.prefix) && !keep.contains($0) }
        schedule = desired.filter { pending[$0.identifier] != $0 }
    }
}
