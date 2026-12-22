import Foundation
import Testing
@testable import VotelyCore

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    return calendar
}()

private func time(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 23, _ minute: Int = 59) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: 17))!
}

@Test func wheelRespectsShortMonthsAndMidnight() {
    let january = time(2028, 1, 31)
    let leap = time(2028, 2, 29)
    #expect(ScheduleAdjustment.step(january, .month, by: 1, calendar: calendar) == leap)
    #expect(ScheduleAdjustment.step(leap, .month, by: 1, preferredDay: 31, calendar: calendar) == time(2028, 3, 31))
    #expect(ScheduleAdjustment.step(leap, .month, by: -1, preferredDay: 31, calendar: calendar) == january)
    #expect(ScheduleAdjustment.step(leap, .year, by: 1, calendar: calendar) == time(2029, 2, 28))
    #expect(ScheduleAdjustment.step(leap, .day, by: 1, calendar: calendar) == time(2028, 3, 1))
    #expect(ScheduleAdjustment.step(time(2029, 1, 1, 0), .hour, by: -1, calendar: calendar) == time(2028, 12, 31))
    #expect(ScheduleAdjustment.step(january, .minute, by: 1, calendar: calendar) == time(2028, 2, 1, 0, 0))
}

@Test func weekdayWheelMovesInBothDirections() {
    let friday = time(2026, 12, 18)
    let monday = time(2026, 12, 21, 0, 0)
    #expect(ScheduleAdjustment.step(friday, .minute, by: 1, weekdaysOnly: true, calendar: calendar) == monday)
    #expect(ScheduleAdjustment.step(monday, .minute, by: -1, weekdaysOnly: true, calendar: calendar) == friday)
    #expect(ScheduleAdjustment.step(monday, .day, by: -1, calendar: calendar) == time(2026, 12, 20, 0, 0))
}

@Test func typingRejectsOverflowAndKeepsTheClock() {
    let date = time(2028, 1, 31)
    #expect(ScheduleAdjustment.entering(2, in: .month, of: date, calendar: calendar) == time(2028, 2, 29))
    for (part, value) in [(Calendar.Component.month, 0), (.month, 13), (.day, 32), (.minute, 60), (.hour, 24), (.year, 0)] {
        #expect(ScheduleAdjustment.entering(value, in: part, of: date, calendar: calendar) == nil)
    }
}

@Test func scrollAndTypeAcrossDaylightSavingTime() {
    var pacific = calendar
    pacific.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    func local(_ hour: Int, _ minute: Int) -> Date {
        pacific.date(from: DateComponents(year: 2027, month: 3, day: 14, hour: hour, minute: minute))!
    }
    #expect(ScheduleAdjustment.step(local(1, 59), .minute, by: 1, calendar: pacific) == local(3, 0))
    #expect(ScheduleAdjustment.entering(2, in: .hour, of: local(1, 30), calendar: pacific) == nil)
    #expect(ScheduleAdjustment.entering(12, in: .hour, of: local(1, 30), calendar: pacific) == local(12, 30))
}
