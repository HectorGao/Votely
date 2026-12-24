import Foundation
import Testing
@testable import VotelyCore

private let shanghai: Calendar = {
    var value = Calendar(identifier: .gregorian)
    value.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    return value
}()

private func at(_ hour: Int, _ minute: Int = 0, day: Int = 13) -> Date {
    shanghai.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
}

private func parseSpeech(_ words: String, now: Date = at(9)) -> Interpretation {
    MandarinTime.parse(words, now: now, calendar: shanghai)
}

@Test(arguments: [
    ("给花浇水，十分钟之后提醒我。", 10), ("给花浇水。再过 10 分钟提醒我一下。", 10),
    ("给花浇水，过二十分钟提醒一下我", 20), ("给花浇水，一刻钟后提醒我", 15),
    ("给花浇水，三刻钟之后提醒我", 45), ("给花浇水，半小时以后提醒我", 30),
    ("给花浇水，半个小时之后提醒我", 30), ("给花浇水，1个半小时后提醒我", 90),
    ("给花浇水，一个半小时后提醒我", 90), ("给花浇水，两个小时之后提醒我", 120),
    ("给花浇水，1.5小时后提醒我", 90), ("给花浇水，一个小时二十分钟后提醒我", 80),
    ("给花浇水，1 小时 10 分钟后，提醒我。", 70), ("给花浇水，2 天之后提醒我。", 2880),
    ("给花浇水，提醒我在30分钟后", 30), ("给花浇水，15分钟后再提醒我", 15)
])
func spokenDelay(_ input: String, _ minutes: Int) {
    let result = parseSpeech(input)
    #expect(result.text == "给花浇水")
    #expect(result.schedule == Schedule(reminder: at(9).addingTimeInterval(Double(minutes * 60))))
    #expect(result.caution == nil)
}

@Test(arguments: [
    ("发报价单，明天下午五点之前提醒我。", 15), ("发报价单，明天下午5点前提醒我", 15),
    ("发报价单。明天 17:00 之前，提醒我一下。", 15), ("发报价单，提醒我在明天下午五点之前", 15),
    ("发报价单，在明天下午 5:00 之前请提醒我", 15), ("发报价单，明天17:00前10分钟提醒我", 10),
    ("发报价单，明天下午五点前半个小时提醒我", 30), ("发报价单，明天17:00以前提醒我。", 15)
])
func beforeClock(_ input: String, _ minutes: Int) {
    let result = parseSpeech(input)
    #expect(result.text == "发报价单")
    #expect(result.schedule.reminder == at(17, day: 14).addingTimeInterval(-Double(minutes * 60)))
    #expect(result.schedule.deadline == at(17, day: 14))
    #expect(result.schedule.leadMinutes == minutes)
    #expect(result.caution == nil)
}

@Test func distinguishBoundaryAndDeadline() {
    let both = parseSpeech("明天下午五点前交稿，提前半小时提醒我")
    #expect(both.text == "交稿")
    #expect(both.schedule.deadline == at(17, day: 14))
    #expect(both.schedule.reminder == at(16,30,day:14))
    #expect(parseSpeech("明天下午五点前交稿").schedule == Schedule(deadline: at(17, day:14)))
    let early = parseSpeech("明天下午五点前提醒我交稿")
    #expect(early.text == "交稿" && early.schedule.reminder == at(16, 45, day: 14))
    #expect(early.schedule.deadline == at(17, day: 14) && early.schedule.leadMinutes == 15)
    #expect(parseSpeech("交稿，明天下午五点提醒我").schedule == Schedule(reminder: at(17,day:14)))
    #expect(parseSpeech("交稿，明天凌晨零点之前提醒我").schedule.reminder == at(23,45))
    #expect(parseSpeech("交稿，上午九点十分之前提醒我").schedule.reminder == at(9,9))
    #expect(parseSpeech("交稿，上午九点十分前20分钟提醒我").schedule.reminder == nil)
    #expect(parseSpeech("交稿，上午九点零一分之前提醒我").caution != nil)
    let uncertain = parseSpeech("交稿，明天九点前提醒我")
    #expect(uncertain.schedule.anchor == nil)
    #expect(uncertain.choices.map(\.time) == [at(8,45,day:14), at(20,45,day:14)])
    #expect(uncertain.choices.first?.schedule.leadMinutes == 15)
    #expect(uncertain.choices.map(\.schedule.deadline) == [at(9,day:14), at(21,day:14)])
    var adjusted = both.schedule
    adjusted.reminder = at(15)
    #expect(adjusted.leadMinutes == nil)
}

@Test(arguments: [
    "给花浇水，多久之后提醒我", "给花浇水，什么时候之前提醒我", "回信，今天上午八点前提醒我",
    "吃饭，别在明天下午5点前提醒我", "不要在半个小时后提醒我", "每周末下午五点前提醒我",
    "收快递，零分钟后提醒我", "交稿，明天下午四点提醒我，晚上八点提醒我",
    "给花浇水，提前十分钟提醒我", "不要提醒我。", "如果要交稿，半个小时后提醒我",
    "写总结，明天之前提醒我", "明天之前提醒我", "写总结，提前十分钟提醒我，提前五分钟提醒我",
    "九点开会，提前十五分钟提醒我", "明天九点到十点开会，提前半小时提醒我",
    "下个月15号下午3点开会，提前半小时提醒我"
])
func unsupportedTimingStaysLiteral(_ text: String) {
    let result = parseSpeech(text)
    #expect(result.schedule.anchor == nil)
    #expect(result.text == text)
}

@Test func advanceFromMeeting() {
    let meeting = "明天下午三点开会"
    #expect(parseSpeech(meeting).schedule.anchor == nil)
    let scheduled = parseSpeech(meeting + "，提前二十分钟提醒我")
    #expect(scheduled.schedule.reminder == at(14,40,day:14))
    #expect(scheduled.schedule.deadline == nil)
    #expect(scheduled.text == meeting)
    var draft = Draft(now:at(9))
    draft.text = meeting
    draft.appendSpeech("提前半个小时提醒我", now:at(10), calendar:shanghai)
    #expect(draft.text == meeting)
    #expect(draft.resolved().schedule.reminder == at(14,30,day:14))
    #expect(draft.resolved().schedule.deadline == nil)
}
@Test func typedThenSpoken() throws {
    var draft = Draft(now: at(7))
    draft.text = "复核明天上午九点的会场。\n别忘了投影仪。"
    let original = draft.text
    draft.appendSpeech("十分钟之后提醒我。", now: at(13,55), calendar: shanghai)
    #expect(draft.text == original)
    #expect(draft.sourceText == original + "\n十分钟之后提醒我。")
    #expect(draft.resolved(calendar: shanghai).schedule == Schedule(reminder: at(14,5)))
    var board = Board()
    let saved = board.save(draft, now: at(13,55), calendar: shanghai)
    let id = try #require(saved)
    let note = try #require(board.note(id))
    #expect(note.text == original && note.original == draft.sourceText)
    var edit = Draft(note: note)
    edit.appendSpeech("明天下午五点之前提醒我", now: at(14), calendar: shanghai)
    #expect(edit.text == original)
    #expect(edit.resolved().schedule.reminder == at(16,45,day:14))
    #expect(edit.resolved().schedule.deadline == at(17, day:14))
    #expect(board.save(edit) == id)
    #expect(board.note(id)?.original == note.original)
    #expect(board.notes.count == 1)
}

@Test func oldNoteAndOpenClock() throws {
    var edit = Draft(note: Note(text:"校对附件", schedule:Schedule(deadline:at(17))))
    #expect(edit.appendSpeech("在截止前二十分钟提醒我", now:at(9), calendar:shanghai) == nil)
    #expect(edit.text == "校对附件")
    #expect(edit.resolved().schedule.deadline == at(17))
    #expect(edit.resolved().schedule.reminder == at(16,40))
    edit.appendSpeech("一个半小时之后提醒我", now:at(14), calendar:shanghai)
    #expect(edit.resolved().schedule == Schedule(reminder:at(15,30), deadline:at(17)))
    #expect(edit.appendSpeech("九点提醒我", now:at(14), calendar:shanghai) != nil)
    #expect(edit.resolved().schedule.reminder == at(15,30))
    var manual = Draft(now: at(8))
    manual.customSchedule = Schedule()
    manual.text = "完成清单"
    manual.appendSpeech("再过十分钟提醒我", now: at(10), calendar: shanghai)
    #expect(manual.text == "完成清单")
    #expect(manual.customSchedule == Schedule(reminder:at(10,10)))
    var added = Draft(now:at(9))
    added.text = "下午五点前交稿"
    added.appendSpeech("提前一刻钟提醒我", now: at(14), calendar:shanghai)
    #expect(added.text == "交稿")
    #expect(added.resolved().schedule.reminder == at(16,45))
    #expect(added.resolved().schedule.deadline == at(17))
    let encoded = try JSONEncoder().encode(added)
    #expect(try JSONDecoder().decode(Draft.self, from: encoded) == added)
}

private func makeNote(_ text: String, board: inout Board) -> UUID {
    var draft = Draft(now: at(9))
    draft.text = text
    return board.save(draft, now:at(9), calendar:shanghai)!
}

@Test func turnAndRestore() throws {
    var board = Board()
    let a = makeNote("想法 A", board:&board)
    let other = makeNote("另一叠", board:&board)
    let b = makeNote("想法 B", board:&board)
    let c = makeNote("想法 C", board:&board)
    board.join(b, onto:c)
    board.join(a, onto:b)
    let top = try #require(board.note(a))
    let original = board.notes
    let stack = board.members(of:top).map(\.id)
    let index = board.notes.firstIndex { $0.id == other }
    #expect(stack.count == 3 && stack.first == a)
    board.cycle(a)
    #expect(board.members(of:top).map(\.id) == [stack[1], stack[2], a])
    board.cycle(stack[1], direction:.previous)
    #expect(board.notes == original)
    board.cycle(a, direction:.previous)
    #expect(board.members(of:top).first?.id == stack[2])
    board.reveal(stack[1])
    #expect(board.members(of:top).map(\.id) == [stack[1],stack[2],a])
    #expect(board.notes.firstIndex { $0.id == other } == index)
    board.complete(a, at:at(11))
    #expect(board.completed.map(\.id) == [a])
    #expect(board.shelved.isEmpty)
    #expect(board.members(of:top).count == 2)
    board.restore(a)
    #expect(board.members(of:top).first?.id == a)
    #expect(board.completed.isEmpty)
    board.toggleFloat(a, separatePosition: .zero)
    let beforeTurn = board
    board.cycle(a)
    #expect(board == beforeTurn)
    board.complete(a, at:at(11))
    board.restore(a)
    #expect(board.note(a)?.isFloating == true)
}

@Test func legacyHistoryAndAlerts() throws {
    var board = Board()
    let task = makeNote("十分钟后提醒我喝水", board:&board)
    let idea = makeNote("随手记", board:&board)
    let reminder = try #require(Reminder.upcoming(in:board, now:at(9)).first)
    board.archive(task, at:at(9,1))
    board.archive(idea, at:at(9,2))
    #expect(board.completed.isEmpty)
    #expect(board.shelved.map(\.id) == [idea,task])
    let bytes = try JSONEncoder().encode(board)
    let legacy = String(decoding:bytes,as:UTF8.self).replacingOccurrences(of: #""closedAs":"shelved","#, with: "")
        .replacingOccurrences(of: #","closedAs":"shelved""#, with: "")
    let decoded = try JSONDecoder().decode(Board.self, from:Data(legacy.utf8))
    #expect(decoded.completed.map(\.id) == [task])
    #expect(decoded.shelved.map(\.id) == [idea])
    board.restore(idea)
    board.restore(task)
    board.complete(task, at:at(9,3))
    board.complete(idea, at:at(9,4))
    #expect(board.completed.map(\.id) == [idea,task])
    #expect(board.visible.isEmpty)
    let plan = ReminderPlan(desired: Reminder.upcoming(in:board, now:at(9,5)), pending:[reminder.identifier:reminder])
    #expect(plan.remove == [reminder.identifier])
    #expect(try JSONDecoder().decode(Board.self, from:JSONEncoder().encode(board)) == board)
    board.restore(task)
    #expect(Reminder.upcoming(in:board, now:at(9,5)) == [reminder])
    #expect(Reminder.upcoming(in:board, now:at(10)).isEmpty)
}

@Test func wheelAndTrackpad() {
    var scroll = StackScroll()
    #expect(scroll.turn(x:0, y:-1, precise:false, phase:.unphased, momentum:false, timestamp:1) == .next)
    #expect(scroll.turn(x:0, y:1, precise:false, phase:.unphased, momentum:false, timestamp:1.02) == .previous)
    #expect(scroll.turn(x:0, y:-4, precise:true, phase:.began, momentum:false, timestamp:2) == nil)
    #expect(scroll.turn(x:1, y:-15, precise:true, phase:.changed, momentum:false, timestamp:2.05) == .next)
    #expect(scroll.turn(x:1, y:-90, precise:true, phase:.changed, momentum:false, timestamp:2.1) == nil)
    #expect(scroll.turn(x:0, y:0, precise:true, phase:.ended, momentum:false, timestamp:2.2) == nil)
    #expect(scroll.turn(x:0, y:-60, precise:true, phase:.began, momentum:true, timestamp:2.3) == nil)
    #expect(scroll.turn(x:1, y:32, precise:true, phase:.began, momentum:false, timestamp:3) == .previous)
    #expect(scroll.turn(x:86, y:-32, precise:true, phase:.began, momentum:false, timestamp:4) == nil)
    #expect(scroll.turn(x:2, y:-24, precise:true, phase:.unphased, momentum:false, timestamp:5) == .next)
    #expect(scroll.turn(x:2, y:-24, precise:true, phase:.unphased, momentum:false, timestamp:5.1) == nil)
    #expect(scroll.turn(x:2, y:-24, precise:true, phase:.unphased, momentum:false, timestamp:5.4) == .next)
}

@Test func spokenBoundarySurvivesDismissalAndRepeats() throws {
    let now = at(9)
    var board = Board()
    let capture = VoiceCapture("明天下午五点前提醒我交稿", now: now, calendar: shanghai)
    let notes = board.insert(capture, at: .zero, now: now, calendar: shanghai)
    let item = try #require(notes.first)
    let alert = at(16, 45, day: 14), deadline = at(17, day: 14)
    #expect(item.text == "交稿")
    #expect(Countdown(note: item, at: now)?.event == alert)
    #expect(Reminder.upcoming(in: board, now: now).count == 1)
    board.acknowledge(item.id, fire: alert)
    let saved = try JSONDecoder().decode(Board.self, from: JSONEncoder().encode(board))
    let acknowledged = try #require(saved.note(item.id))
    #expect(Countdown(note: acknowledged, at: alert)?.event == deadline)
    #expect(acknowledged.edgeSignal(at: deadline) == .expired)
    #expect(saved.remindersDue(at: deadline).isEmpty)
    let daily = parseSpeech("每天下午五点前提醒我交稿").schedule
    #expect(daily.reminder == at(16,45) && daily.deadline == at(17))
    let next = try #require(daily.nextCycle(after: at(17), calendar: shanghai))
    #expect(next.reminder == alert && next.deadline == deadline)
    let conflicting = parseSpeech("明天下午五点前提醒我六点前交稿")
    #expect(conflicting.caution != nil && conflicting.schedule.anchor == nil)
}
