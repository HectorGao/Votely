import Foundation

/// Calendar math shared by scroll, keyboard and accessibility controls.
public enum ScheduleAdjustment {
    public static func step(_ date: Date, _ part: Calendar.Component, by amount: Int,
                            preferredDay: Int? = nil, weekdaysOnly: Bool = false,
                            calendar: Calendar = .current) -> Date? {
        guard var next = calendar.date(byAdding: part, value: amount, to: date) else { return nil }
        // While rolling through a short month, remember the day the user
        // started on, e.g. Jan 31 → Feb 29 → Mar 31.
        if part == .month || part == .year, let preferredDay,
           let days = calendar.range(of: .day, in: .month, for: next) {
            let day = min(max(preferredDay, days.lowerBound), days.upperBound - 1)
            let offset = day - calendar.component(.day, from: next)
            guard let adjusted = calendar.date(byAdding: .day, value: offset, to: next) else { return nil }
            next = adjusted
        }
        // Keep the direction of travel. Normalizing a Sunday to Monday
        // would otherwise trap the user on Monday when stepping backwards.
        if weekdaysOnly {
            while !(2...6).contains(calendar.component(.weekday, from: next)) {
                guard let day = calendar.date(byAdding: .day, value: amount < 0 ? -1 : 1, to: next) else { return nil }
                next = day
            }
        }
        guard calendar.component(.era, from: date) == calendar.component(.era, from: next),
              (1...9999).contains(calendar.component(.year, from: next)) else { return nil }
        return next
    }

    /// Typing sets a wall-clock value. Unlike scrolling, a number outside
    /// the selected unit's range shouldn't carry into an adjacent unit.
    public static func entering(_ value: Int, in part: Calendar.Component, of date: Date,
                                calendar: Calendar = .current) -> Date? {
        guard (0...9999).contains(value) else { return nil }
        if part == .hour || part == .minute {
            let hour = part == .hour ? value : calendar.component(.hour, from: date)
            let minute = part == .minute ? value : calendar.component(.minute, from: date)
            guard hour < 24, minute < 60,
                  let result = calendar.date(bySettingHour: hour, minute: minute,
                                             second: calendar.component(.second, from: date),
                                             of: date, matchingPolicy: .strict),
                  calendar.isDate(date, inSameDayAs: result) else { return nil }
            return result
        }
        guard value > 0, [.year, .month, .day].contains(part),
              let next = step(date, part, by: value - calendar.component(part, from: date), calendar: calendar),
              calendar.component(part, from: next) == value else { return nil }
        return next
    }
}
