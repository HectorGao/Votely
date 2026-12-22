import Foundation

public enum RepeatRule: String, Codable, CaseIterable, Sendable {
    case daily, weekdays, weekly

    public var name: String {
        switch self {
        case .daily: "每天"
        case .weekdays: "工作日"
        case .weekly: "每周"
        }
    }

    public func label(for date: Date, calendar: Calendar = .current) -> String {
        guard self == .weekly else { return name }
        return name + ["日", "一", "二", "三", "四", "五", "六"][calendar.component(.weekday, from: date) - 1]
    }

    /// Match wall-clock components, not intervals of 86,400 seconds.
    public func patterns(for anchor: Date, calendar: Calendar = .current) -> [DateComponents] {
        let clock = calendar.dateComponents([.hour, .minute, .second], from: anchor)
        let days: [Int]
        switch self {
        case .daily: return [clock]
        case .weekdays: days = Array(2...6)
        case .weekly: days = [calendar.component(.weekday, from: anchor)]
        }
        return days.map { day in
            var pattern = clock
            pattern.weekday = day
            return pattern
        }
    }

    public func next(after reference: Date, matching anchor: Date, calendar: Calendar = .current) -> Date? {
        patterns(for: anchor, calendar: calendar).compactMap {
            calendar.nextDate(after: reference, matching: $0, matchingPolicy: .nextTime)
        }.min()
    }
}

extension Schedule {
    public var repeatingLabel: String? {
        guard let repetition, let first = regularReminder ?? reminder else { return nil }
        return repetition.label(for: first)
    }

    /// Align a weekend selection with Monday and preserve a related deadline.
    public mutating func setRepeat(_ value: RepeatRule?, calendar: Calendar = .current) {
        repetition = reminder == nil ? nil : value
        if value == nil { regularReminder = nil }
        guard let first = reminder, repetition == .weekdays,
              !(2...6).contains(calendar.component(.weekday, from: first)),
              let date = RepeatRule.weekdays.next(after: first, matching: first, calendar: calendar) else { return }
        self = shifted(to: date, calendar: calendar)
    }

    public func nextCycle(after now: Date, calendar: Calendar = .current) -> Schedule? {
        guard let repetition, let clock = regularReminder ?? reminder,
              let next = repetition.next(after: max(clock, now), matching: clock, calendar: calendar) else { return nil }
        return shifted(to: next, calendar: calendar)
    }

    /// Keep the current occurrence actionable throughout its day. On wake or
    /// launch jump over missed days without manufacturing completion history.
    public func currentCycle(on now: Date, calendar: Calendar = .current) -> Schedule {
        guard let repetition, let first = reminder, first < calendar.startOfDay(for: now),
              let next = repetition.next(after: calendar.startOfDay(for: now).addingTimeInterval(-1),
                                         matching: regularReminder ?? first, calendar: calendar) else { return self }
        return shifted(to: next, calendar: calendar)
    }

    private func shifted(to date: Date, calendar: Calendar) -> Schedule {
        guard let previous = regularReminder ?? reminder else { return self }
        var changed = self
        changed.reminder = date
        changed.regularReminder = nil
        changed.leadMinutes = leadMinutes
        if let deadline {
            let offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: previous),
                                                  to: calendar.startOfDay(for: date)).day ?? 0
            changed.deadline = calendar.date(byAdding: .day, value: offset, to: deadline)
        }
        return changed
    }
}
