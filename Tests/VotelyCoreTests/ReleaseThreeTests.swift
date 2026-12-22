import Foundation
import Testing
@testable import VotelyCore

private let cnCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    return calendar
}()

private func time(_ day: Int, _ hour: Int = 9, _ minute: Int = 0) -> Date {
    cnCalendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
}

private func add(_ text: String, _ board: inout Board, plan: Schedule? = nil) -> UUID {
    var draft = Draft(now: time(18, 8))
    draft.text = text
    draft.customSchedule = plan
    return board.save(draft, now: time(18, 8), calendar: cnCalendar)!
}

@Test func examplesSurviveReinstallWithoutReplacingEdits() throws {
    var board = Board()
    let personal = add("个人记录", &board)
    let original = board.note(personal)
    board.showExamples(installation: "first", at: .zero, now: time(18))
    let samples = board.active.filter { $0.example != nil }
    #expect(samples.count == 3 && board.visible.count == 2)
    #expect(samples.map(\.example) == [0, 1, 2])
    #expect(samples.allSatisfy { $0.schedule.anchor == nil })
    board.cycle(samples[0].id)
    let state = board
    board.showExamples(installation: "first", at: .zero, now: time(19))
    #expect(board == state)
    var edit = Draft(note: samples[0])
    edit.text = "已经编辑的卡片"
    #expect(board.save(edit) == samples[0].id)
    var unsaved = Draft(note: samples[1])
    unsaved.text = "还没点保存"
    board.drafts[unsaved.key] = unsaved
    board.hideExamples(at: time(19))
    #expect(board.active.count == 3 && board.completed.isEmpty)
    board.showExamples(installation: "first", at: .zero, now: time(20))
    #expect(board.active.count == 3)
    board.showExamples(installation: "second", at: .zero, now: time(21))
    board.showExamples(installation: "third", at: .zero, now: time(22))
    #expect(board.active.count == 6 && board.notes.count == 6)
    #expect(board.note(personal) == original)
    #expect(board.note(samples[0].id)?.text == edit.text)
    #expect(board.drafts[unsaved.key] == unsaved)
    #expect(try JSONDecoder().decode(Board.self, from: JSONEncoder().encode(board)) == board)
}

@Test(arguments: [
    ("每天晚上八点提醒我吃饭", "吃饭", RepeatRule.daily, time(18,20)),
    ("每天上午八点提醒我喝水", "喝水", .daily, time(19,8)),
    ("写周报，每周五下午四点提醒我", "写周报", .weekly, time(18,16)),
    ("每周五上午九点提醒我写周报", "写周报", .weekly, time(25,9)),
    ("每周一上午 9:00 提醒我开会。", "开会", .weekly, time(21,9)),
    ("每天 17:00 之前提醒我", "每天 17:00 之前提醒我", .daily, time(18,16,45)),
    ("每个工作日上午九点提醒我打卡", "打卡", .weekdays, time(21,9)),
    ("提醒我工作日下午三点喝水", "喝水", .weekdays, time(18,15)),
    ("每晚十点提醒我看书", "看书", .daily, time(18,22))
])
func recurringSpeech(_ words: String, _ expectedText: String, _ rule: RepeatRule, _ first: Date) {
    let result = MandarinTime.parse(words, now: time(18,10), calendar: cnCalendar)
    #expect(result.text == expectedText)
    #expect(result.schedule.repetition == rule)
    #expect(result.schedule.reminder == first)
    #expect(result.caution == nil)
}

@Test func repeatAcrossWeekendAndUndo() throws {
    var board = Board()
    var plan = Schedule(reminder: time(18, 9), deadline: time(18, 11))
    plan.setRepeat(.weekdays, calendar: cnCalendar)
    let id = add("周例会", &board, plan: plan)
    board.complete(id, at: time(18,9,5), calendar: cnCalendar)
    let monday = try #require(board.active.first)
    #expect(board.completed.map(\.id) == [id])
    #expect(monday.schedule.reminder == time(21,9))
    #expect(monday.schedule.deadline == time(21,11))
    #expect(monday.schedule.repetition == .weekdays)
    board.restore(id, calendar: cnCalendar)
    #expect(board.active.map(\.id) == [id])
    #expect(board.note(id)?.schedule == plan)
    board.snooze(id, now: time(18, 9, 6))
    #expect(board.note(id)?.schedule.reminder == time(18,9,16))
    let snoozed = try #require(board.note(id).flatMap(Reminder.init))
    #expect(snoozed.requests(at: time(18,9,7), calendar: cnCalendar).count == 6)
    board.complete(id, at: time(18,9,17), calendar: cnCalendar)
    let regenerated = try #require(board.active.first)
    #expect(regenerated.schedule.reminder == time(21,9))
    var updated = Draft(note: regenerated)
    updated.text = "不要覆盖下一次修改"
    #expect(board.save(updated) == regenerated.id)
    board.restore(id, calendar: cnCalendar)
    #expect(board.active.count == 2)
    #expect(board.active.filter { $0.schedule.repetition != nil }.map(\.text) == [updated.text])
    board.advanceRepeats(at: time(23, 10), calendar: cnCalendar)
    #expect(board.note(regenerated.id)?.schedule.reminder == time(23,9))
    #expect(board.note(regenerated.id)?.schedule.deadline == time(23,11))
    board.advanceRepeats(at: time(26,10), calendar: cnCalendar)
    #expect(board.note(regenerated.id)?.schedule.reminder == time(28,9))
}

@Test func recurringNotificationsAndStartBoundary() throws {
    var plan = Schedule(reminder: time(19,9), deadline: time(19,12))
    plan.setRepeat(.weekdays, calendar: cnCalendar)
    #expect(plan.reminder == time(21,9))
    #expect(plan.deadline == time(21,12))
    let item = try #require(Reminder(Note(text: "工作日", schedule: plan)))
    let slots = item.requests(at: time(18,10), calendar: cnCalendar)
    #expect(slots.compactMap(\.pattern?.weekday) == [2,3,4,5,6])
    #expect(Set(slots.map(\.identifier)).count == 5)
    let pending = Dictionary(uniqueKeysWithValues: slots.map { ($0.identifier, $0) })
    #expect(ReminderPlan(desired: [], pending: pending).remove.count == 5)
    #expect(ReminderPlan(desired: slots, pending: pending).schedule.isEmpty)
    let future = item.requests(at: time(17, 8), calendar: cnCalendar)
    #expect(!future.isEmpty)
    #expect(future.allSatisfy { entry in
        if let clock = entry.pattern {
            let next = cnCalendar.nextDate(after: time(17,8), matching: clock, matchingPolicy: .nextTime)!
            return next >= time(21,9)
        }
        return entry.delivery.map { $0 >= time(21,9) } ?? false
    })
    plan.setRepeat(.weekly, calendar: cnCalendar)
    let weekly = try #require(Reminder(Note(text: "每周", schedule: plan)))
    #expect(weekly.requests(at: time(18,10), calendar: cnCalendar).first?.pattern?.weekday == 2)
    plan.reminder = nil
    #expect(plan.repetition == nil)
}

@Test func daylightSavingAndDailyRefresh() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let before = try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 8)))
    let next = try #require(RepeatRule.daily.next(after: before, matching: before, calendar: cal))
    #expect(cal.component(.hour, from: next) == 8)
    #expect(next.timeIntervalSince(before) == 23 * 3600)
    var draft = Draft(now: time(18,9))
    draft.text = "整理资料"
    draft.appendSpeech("工作日上午九点提醒我", now: time(18,10), calendar: cnCalendar)
    #expect(draft.text == "整理资料")
    #expect(draft.resolved().schedule.repetition == .weekdays)
    #expect(draft.resolved().schedule.reminder == time(21,9))
}

@Test(arguments: [
    ("买牛奶，然后取快递，最后给小林回电话。", ["买牛奶","取快递","给小林回电话"]),
    ("买牛奶然后取快递再写周报", ["买牛奶","取快递","写周报"]),
    ("写周报、给客户回电话、检查邮件", ["写周报","给客户回电话","检查邮件"]),
    ("1. 整理材料\n2. 预约会议室\n3. 联系同事", ["整理材料","预约会议室","联系同事"]),
    ("第一，带电脑，第二，准备发言，第三，交材料", ["带电脑","准备发言","交材料"]),
    ("给花浇水，十分钟后提醒我；明天下午五点前交稿", ["给花浇水，十分钟后提醒我","明天下午五点前交稿"]),
    ("每天上午九点提醒我喝水，然后准备材料", ["每天上午九点提醒我喝水","准备材料"])
])
func separateActions(_ raw: String, _ expected: [String]) {
    #expect(TaskSplitter.suggest(raw, now: time(18,8), calendar: cnCalendar) == expected)
}

@Test(arguments: [
    "买牛奶、鸡蛋和面包", "明天下午三点开会，提前半小时提醒我", "给花浇水，十分钟后提醒我",
    "明天下午四点半提醒我，五点前把评审稿发给林老师。", "只有一条", "写一个工具，让大家更容易找到资料",
    "明天上午九点提醒我，给小林回电话", "今天风很轻，海面很平静。"
])
func keepOne(_ raw: String) {
    #expect(TaskSplitter.suggest(raw, now: time(18,8), calendar: cnCalendar).isEmpty)
}

@Test func splitOrderAndSchedule() throws {
    var board = Board()
    var original = Draft(now: time(18,8))
    original.text = "给花浇水，十分钟后提醒我；明天下午五点前交稿；买牛奶"
    original.splitRows = TaskSplitter.suggest(original.text, now: time(18,8), calendar: cnCalendar)
    let position = CGPoint(x: -860, y: 540)
    let ids = board.saveSplit(original, position: position, now: time(18,8), calendar: cnCalendar)
    #expect(ids.count == 3 && board.visible.count == 1)
    let first = try #require(board.visible.first)
    let stack = board.members(of: first)
    #expect(stack.map(\.id) == ids)
    #expect(stack.map(\.text) == ["给花浇水","交稿","买牛奶"])
    #expect(stack.map(\.schedule.reminder) == [time(18,8,10),nil,nil])
    #expect(stack.map(\.schedule.deadline) == [nil,time(19,17),nil])
    #expect(stack.allSatisfy { $0.position == position && $0.isMarked })
    #expect(first.original == original.text)
    board.complete(first.id, at: time(18,8,5))
    #expect(board.visible.first?.text == "交稿")
    #expect(board.active.count == 2)
    let before = board
    original.splitRows = ["任务一"," "]
    let result = board.saveSplit(original, position: position, now: time(18,8), calendar: cnCalendar)
    #expect(result.isEmpty && board == before)
}

@Test func splitExistingAndDraftRecovery() throws {
    var board = Board()
    let id = add("原始便签", &board, plan: Schedule(reminder: time(18,11)))
    var pending = Draft(now: time(18))
    pending.text = "不要动这份草稿"
    board.drafts[pending.key] = pending
    var edit = Draft(note: board.note(id), now: time(18))
    edit.text = "写方案，再发邮件"
    edit.splitRows = ["整理方案","发邮件"]
    board.drafts[edit.key] = edit
    let read = try JSONDecoder().decode(Board.self, from: JSONEncoder().encode(board))
    #expect(read.drafts[edit.key] == edit)
    let ids = board.saveSplit(edit, position: .zero, now: time(18,9), calendar: cnCalendar)
    #expect(ids.first == id && ids.count == 2)
    #expect(board.drafts == [pending.key: pending])
    #expect(board.note(id)?.text == "整理方案")
    #expect(board.note(id)?.schedule.reminder == time(18,11))
    #expect(board.active.last?.schedule.anchor == nil)
}

@Test func preservingMovedRepeatWhenRestoringHistory() throws {
    var board = Board()
    var plan = Schedule(reminder: time(18))
    plan.setRepeat(.daily, calendar: cnCalendar)
    let id = add("走一走", &board, plan: plan)
    board.complete(id, at: time(18, 10), calendar: cnCalendar)
    let successor = try #require(board.active.first)
    let location = CGPoint(x: 300, y: 540)
    board.move(successor.id, to: location)
    board.restore(id, calendar: cnCalendar)
    #expect(board.note(successor.id)?.position == location)
    #expect(board.note(id)?.schedule.repetition == nil)
    #expect(board.active.filter { $0.schedule.repetition != nil }.map(\.id) == [successor.id])
}

@Test func notificationOpeningAfterDaysAway() throws {
    var plan = Schedule(reminder: time(18, 9))
    plan.setRepeat(.weekdays, calendar: cnCalendar)
    var card = Note(text: "跟进", schedule: plan)
    let record = try #require(Reminder(card))
    let slots = record.requests(at: time(18, 8), calendar: cnCalendar)
    let monday = try #require(slots.first { $0.pattern?.weekday == 2 })
    let friday = try #require(slots.first { $0.pattern?.weekday == 6 })
    card.schedule = plan.currentCycle(on: time(21, 10), calendar: cnCalendar)
    let current = try #require(Reminder(card))
    #expect(monday.matches(current, deliveredAt: time(21, 9, 1), calendar: cnCalendar))
    #expect(!friday.matches(current, deliveredAt: time(18, 9, 1), calendar: cnCalendar))
    #expect(!friday.matches(current, deliveredAt: time(21, 9, 1), calendar: cnCalendar))
    card.schedule.reminder = time(21, 14)
    let changed = try #require(Reminder(card))
    #expect(!monday.matches(changed, deliveredAt: time(21, 9, 1), calendar: cnCalendar))
    card.schedule = plan
    card.schedule.setRepeat(nil)
    let once = try #require(Reminder(card))
    #expect(!friday.matches(once, deliveredAt: time(18, 9, 1), calendar: cnCalendar))
}
