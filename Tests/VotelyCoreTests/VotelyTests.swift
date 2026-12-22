import CoreGraphics
import Foundation
import Testing
@testable import VotelyCore

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    return c
}()

private func instant(_ hour: Int = 9, _ minute: Int = 0, day: Int = 13) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
}

private func parse(_ text: String, at now: Date = instant()) -> Interpretation {
    MandarinTime.parse(text, now: now, calendar: calendar)
}

@Test(arguments: [
    "今天下午四点半提醒我，五点前把评审稿发给林老师。",
    "今天下午 4:30提醒我 5:00前把评审稿发给林老师",
    "今天16:30提醒我，17:00前把评审稿发给林老师",
    "今天下午四点三十分提醒我，下午五点前把评审稿发给林老师。"
])
func dualTimes(_ text: String) {
    let result = parse(text)
    #expect(result.text == "把评审稿发给林老师")
    #expect(result.schedule == Schedule(reminder: instant(16,30), deadline: instant(17)))
}

@Test func language() {
    #expect(parse("明天上午 9:30提醒我给小林回电话。").schedule.reminder == instant(9,30,day:14))
    #expect(parse("明天下午3点提醒我，4点前发邮件").schedule.deadline == instant(16,day:14))
    #expect(parse("今晚七点提醒我取快递").schedule == Schedule(reminder: instant(19)))
    #expect(parse("提醒我十分钟后接水").schedule.reminder == instant(9,10))
    #expect(parse("半小时后提醒我休息").schedule.reminder == instant(9,30))
    #expect(parse("今晚七点一刻提醒我吃饭").schedule.reminder == instant(19,15))
    #expect(parse("周五下午五点前交摘要").schedule == Schedule(deadline: instant(17,day:18)))
    #expect(parse("下周一上午十点前出发").schedule.deadline == instant(10,day:14))
    #expect(parse("12月24日18:00前提交预算").schedule.deadline == instant(18,day:24))
    #expect(parse("周五交摘要").schedule == Schedule(deadline: instant(0,day:19), allDay: true))
    #expect(parse("周五交摘要").schedule.overdue(at: instant(23,59,day:18)) == false)
    #expect(parse("周五交摘要").schedule.overdue(at: instant(0,day:19)))
    #expect(parse("10分钟后提醒我站起来", at: instant(23,55)).schedule.reminder == instant(0,5,day:14))
    #expect(parse("今晚十二点提醒我发生日祝福").schedule.reminder == instant(0,day:14))
    #expect(parse("明晚12:15提醒我打车").schedule.reminder == instant(0,15,day:15))
    #expect(parse("一刻钟后提醒我休息").schedule.reminder == instant(9,15))
    #expect(parse("提醒我在明天上午十点交报告").schedule.reminder == instant(10,day:14))
    #expect(parse("明天下午 3 点 30 分提醒我，4点前交稿").schedule ==
            Schedule(reminder: instant(15,30,day:14), deadline: instant(16,day:14)))
    #expect(parse("下午3点提醒我在5点前回邮件").text == "回邮件")
    #expect(parse("想设计一个带提醒功能的日历").caution == nil)
    #expect(parse("2027年1月4号下午3点提醒我").schedule.reminder ==
            calendar.date(from: DateComponents(year:2027,month:1,day:4,hour:15)))
}

@Test func ambiguity() {
    let parsed = parse("九点提醒我回电话", at: instant(16,30))
    #expect(parsed.choices.map(\.time) == [instant(21),instant(9,day:14)])
    #expect(parsed.text == "九点提醒我回电话")
    #expect(parsed.schedule == Schedule())
    #expect(parse("明天九点前交材料").choices.map(\.time) == [instant(9,day:14),instant(21,day:14)])
    #expect(parse("明天09:00提醒我检查").schedule.reminder == instant(9,day:14))
}

@Test(arguments: [
    "也许能把海浪的声音做成一张明信片。","明天要是有空就看看","明天早上九点有会","我想做一个提醒软件",
    "上午八点提醒我早起","今晚27点提醒我出发","今天12:60前提交","不要提醒我明天下午三点的事",
    "2月30日16:00提醒我回电话","明天上午九点提醒我，下午两点提醒我",
    "今天18:00提醒我，17:00前交稿","电话 1234567890","如果周五下午五点前有空就去",
    "下个月15号下午3点提醒我","下下周一下午三点提醒我申请经费","每隔两天晚上八点提醒我吃饭",
    "每月五日下午四点提醒我写周报","明天交朋友","明年1月4日15:00提醒我交材料"
])
func leaveOriginal(_ text: String) {
    #expect(parse(text).schedule == Schedule())
    #expect(parse(text).text == text)
}

@Test func clockBoundaries() {
    let deadline = instant(10,day:14)
    let both = Schedule(reminder: instant(10), deadline: deadline)
    #expect(both.urgency(at: instant(9)) == .distant)
    #expect(both.urgency(at: instant(10)) == .today)
    #expect(both.urgency(at: instant(9,day:14)) == .soon)
    #expect(both.urgency(at: deadline) == .expired)
    #expect(both.status(at: deadline) == "现在截止")
    #expect(both.alertDue(at: instant(10)))
    let reminder = Schedule(reminder: instant(10))
    #expect(reminder.urgency(at: deadline) == .soon)
    #expect(reminder.status(at: deadline) == "提醒时间已到")
    #expect(Schedule().urgency(at: instant()) == .none)
}

private func add(_ text: String, into board: inout Board, position: CGPoint = .zero) -> UUID {
    var draft = Draft(now: instant())
    draft.text = text
    return board.save(draft, position: position, now: instant(), calendar: calendar)!
}

@Test func reminderReschedule() throws {
    var board = Board()
    let id = add("今天下午四点半提醒我，五点前把评审稿发给林老师", into: &board)
    board.snooze(id, now: instant(16,55))
    let note = try #require(board.note(id))
    #expect(note.schedule.reminder == instant(17,5))
    #expect(note.schedule.deadline == instant(17))
    #expect(note.schedule.urgency(at: instant(17,1)) == .expired)
    #expect(note.original != nil)
}

@Test func draftIsolationAndStack() throws {
    var board = Board()
    let a = add("甲", into: &board)
    let b = add("乙", into: &board)
    let c = add("丙", into: &board)
    var edit = Draft(note: board.note(a))
    edit.text = "仅修改甲"
    board.drafts[edit.key] = edit
    board.join(a, onto:b)
    board.join(c, onto:b)
    board.reveal(b)
    #expect(board.visible.map(\.id) == [b])
    #expect(board.save(edit) == a)
    #expect(board.note(b)?.text == "乙")
    #expect(board.note(a)?.text == edit.text)
    #expect(board.drafts.isEmpty)
    let moved = CGPoint(x:-1350,y:25)
    board.move(b, to:moved)
    #expect(board.active.allSatisfy { $0.position == moved })
    board.toggleFloat(b, separatePosition: .zero)
    #expect(board.visible.count == 2)
    #expect(board.note(b)?.position == .zero)
    #expect(board.note(a)?.isFloating == false)
    board.toggleFloat(b, separatePosition: .zero)
    #expect(board.visible.count == 1)
    #expect(board.note(b)?.position == moved)
    board.detach(c, to:.zero)
    #expect(board.visible.count == 2)
    board.archive(a, at:instant())
    #expect(board.save(edit) == nil)
    board.restore(a)
    #expect(board.members(of: try #require(board.note(a))).count == 2)
}

@Test func diskAndLayout() throws {
    var board = Board()
    let first = add("想法", into: &board)
    var draft = Draft(note: board.note(first))
    draft.text = "未完成的文字"
    board.drafts[draft.key] = draft
    let file = BoardFile(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("board.json"))
    try file.write(board)
    #expect(try file.read() == board)
    let screen = CGRect(x:0,y:0,width:1440,height:900)
    let frame = Placement.frame(top: CGPoint(x:5000,y:4500), size: CGSize(width:330,height:200), screens:[screen])
    #expect(screen.contains(frame))
    var occupied: [CGRect] = []
    for _ in 1...10 {
        let size = CGSize(width:330,height:200)
        let point = Placement.freePoint(size:size, screen:screen, occupied:occupied)
        let rect = Placement.frame(top:point, size:size, screens:[screen])
        #expect(!occupied.contains(where: { $0.intersects(rect) }))
        occupied.append(rect)
    }
}

@Test func safeAmbiguousChoiceAndRecovery() throws {
    var board = Board()
    let id = add("九点提醒我回电话", into: &board)
    let pending = try #require(board.note(id))
    #expect(pending.choices.count == 2)
    #expect(pending.pendingReason != nil)
    #expect(Reminder.upcoming(in: board, now: instant()).isEmpty)
    board.setSchedule(pending.choices[0].schedule, for: id)
    #expect(board.note(id)?.pendingReason == nil)
    #expect(Reminder.upcoming(in: board, now: instant()).count == 1)
    board.setSchedule(Schedule(), for: id)
    #expect(Reminder.upcoming(in: board, now: instant()).isEmpty)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let bytes = Data("partial data".utf8)
    try bytes.write(to: url)
    #expect(throws: (any Error).self) { try BoardFile(url: url).read() }
    #expect(try Data(contentsOf: url) == bytes)
}
