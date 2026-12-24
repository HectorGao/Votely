import Foundation
import Testing
@testable import VotelyCore

private let local: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    return calendar
}()

private func jan(_ d: Int, _ h: Int = 0, _ m: Int = 0) -> Date {
    local.date(from: DateComponents(year: 2027, month: 1, day: d, hour: h, minute: m))!
}

private let today = local.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 9))!
private func typed(_ raw: String, at now: Date = today) -> Interpretation {
    var draft = Draft(now: now)
    draft.text = raw
    return draft.resolved(calendar: local)
}

@Test(arguments: ["2027年1月8号要做ppt汇报。", "2027 年 1 月 8 日 做ppt汇报", "2027-01-08 做ppt汇报",
                  "做ppt汇报，2027/1/8", "在2027.1.8要做ppt汇报", "2027年1月8日，做ppt汇报"])
func typeCalendarTasks(_ raw: String) throws {
    let task = typed(raw)
    #expect(task.text == "做ppt汇报")
    #expect(task.schedule == Schedule(reminder: jan(8, 9), deadline: jan(9), allDay: true))
    #expect(task.caution == nil)
    let day = try #require(task.schedule.displayedDeadline)
    #expect(local.isDate(day, inSameDayAs: jan(8)))
    #expect(!task.schedule.overdue(at: jan(8, 23, 59)))
    #expect(task.schedule.overdue(at: jan(9)))
    #expect(TaskSplitter.suggest(raw, now: today, calendar: local).isEmpty)
}

@Test func typeCalendarWithTime() {
    let task = typed("2027年1月8号下午三点要做PPT汇报")
    #expect(task.text == "做PPT汇报")
    #expect(task.schedule.reminder == jan(8, 14, 45))
    #expect(task.schedule.deadline == jan(8, 15))
    #expect(task.schedule.leadMinutes == 15)
    let early = typed("2027-01-08 15:30 汇报，提前半小时提醒我")
    #expect(early.schedule.reminder == jan(8, 15))
    #expect(early.schedule.deadline == jan(8, 15, 30))
    let requested = typed("2027年1月8号要做ppt汇报，上午8点提醒我")
    #expect(requested.text == "做ppt汇报")
    #expect(requested.schedule == Schedule(reminder: jan(8, 8), deadline: jan(9), allDay: true))
    #expect(typed("2027年1月8日早上八点提醒我交稿").schedule == Schedule(reminder: jan(8, 8)))
    #expect(typed("2027-01-08 17:00前交稿").schedule == Schedule(deadline: jan(8, 17)))
    #expect(typed("2027年1月8日3点做PPT汇报").choices.map(\.schedule.deadline) == [jan(8, 3), jan(8, 15)])
    #expect(typed("明天要做PPT汇报", at: jan(7, 10)).schedule.reminder == jan(8, 9))
    #expect(typed("1月8日PPT汇报", at: jan(8, 12)).schedule.reminder == jan(8, 12, 10))
    #expect(typed("2027年1月8日做PPT汇报", at: jan(8, 23, 55)).caution != nil)
}

@Test func typedClockOverridesAndDraftRoundTrip() throws {
    let raw = "2027年1月8号要做ppt汇报"
    var draft = Draft(now: today)
    draft.text = raw
    var board = Board()
    let addition = board.save(draft, now: today, calendar: local)
    let id = try #require(addition)
    let saved = try #require(board.note(id))
    #expect(saved.text == "做ppt汇报")
    #expect(saved.original == raw)
    #expect(saved.schedule.reminder == jan(8, 9))
    #expect(saved.schedule.deadline == jan(9))
    #expect(saved.schedule.allDay)
    draft.customSchedule = Schedule()
    #expect(draft.resolved(calendar: local).text == raw)
    #expect(draft.resolved(calendar: local).schedule == Schedule())
    draft.customSchedule = Schedule(reminder: jan(6, 10))
    #expect(draft.resolved(calendar: local).schedule == draft.customSchedule)
    let blank = Note(text: "待定", now: today)
    var edit = Draft(note: blank, now: today)
    edit.text = raw
    #expect(edit.inlineReminder(for: blank, now: today, calendar: local)?.schedule == saved.schedule)
    var timed = Draft(note: saved, now: today)
    timed.text = "2027年1月9号要做ppt汇报"
    #expect(timed.inlineReminder(for: saved, now: today, calendar: local) == nil)
    #expect(timed.resolved(calendar: local).schedule == saved.schedule)
}

@Test func typedQuietAndNotATask() {
    for text in ["2027年1月8号要做ppt汇报，不要提醒", "2027年1月8号做ppt汇报，只设截止", "只设截止，2027年1月8号做ppt汇报"] {
        #expect(typed(text).schedule == Schedule(deadline: jan(9), allDay: true))
    }
    for text in ["2027年1月8号", "2027年1月8号是星期五", "2027年1月8日已完成汇报", "文件 2027-01-08.pdf",
                 "如果2027年1月8号要做汇报", "2026年1月8日做汇报", "2027年2月29号要做PPT汇报",
                 "2027年1月8日做汇报或2027年1月9日做汇报", "2027年1月8日不用做汇报"] {
        #expect(typed(text).schedule == Schedule())
        #expect(typed(text).text == text)
    }
}

@Test func explicitTypedTimeTakesPrecedence() {
    let clock = typed("2027年1月8日15:00做汇报，14:00提醒我")
    #expect(clock.text == "做汇报")
    #expect(clock.schedule == Schedule(reminder: jan(8,14), deadline: jan(8,15)))
    let early = typed("2027年1月8号要做ppt汇报，提前一天提醒我")
    #expect(early.schedule == Schedule(reminder: jan(7,9), deadline: jan(9), allDay: true))
    #expect(typed("2027年1月8日15:00做汇报，16:00提醒我").schedule == Schedule())
    #expect(typed("2027-01-08 Present the slides").schedule == Schedule(reminder: jan(8,9), deadline: jan(9), allDay: true))
    #expect(typed("2027-01-08 15:00 Present the slides").schedule.reminder == jan(8, 14,45))
    #expect(typed("2027-01-08 A quiet day").schedule == Schedule())
}

@Test func typedChoiceShowsTheEventAndKeepsItsDeadline() throws {
    var draft = Draft(now: today)
    draft.text = "2027年1月8号三点做汇报"
    let pm = try #require(draft.resolved(calendar: local).choices.last)
    #expect(pm.displayedTime == jan(8, 15))
    var board = Board()
    let pending = board.save(draft, now: today, calendar: local)
    let id = try #require(pending)
    board.choose(pm, for: id)
    #expect(board.note(id)?.original == draft.text)
    #expect(board.note(id)?.text == "做汇报")
    #expect(board.note(id)?.schedule.reminder == jan(8, 14,45))
    #expect(board.note(id)?.schedule.deadline == jan(8, 15))
    draft.text = "2027年1月8号做汇报，八点提醒我"
    let am = try #require(draft.resolved(calendar: local).choices.first)
    draft.choose(am)
    #expect(draft.text == "做汇报")
    #expect(draft.resolved(calendar: local).schedule == Schedule(reminder: jan(8, 8), deadline: jan(9), allDay: true))
}

@Test func calendarLanguageDoesNotSwallowDeadlineMarkersOrMalformedTime() {
    let due = typed("2027年1月8日之前完成汇报")
    #expect(due.text == "完成汇报")
    #expect(due.schedule == Schedule(deadline: jan(9), allDay: true))
    let broken = typed("2027年1月8日15:7做PPT汇报")
    #expect(broken.caution != nil)
    #expect(broken.schedule == Schedule())
    #expect(typed("明天要下雨").schedule == Schedule())
    #expect(typed("2027年1月8日做PPT汇报（不要提醒）").text == "做PPT汇报")
    #expect(typed("2027年1月8日做PPT汇报，请在上午8点提醒我").text == "做PPT汇报")
    #expect(typed("明天15:00有个PPT汇报", at: jan(7, 10)).schedule.reminder == jan(8, 14, 45))
}
