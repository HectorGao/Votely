import Foundation
import Testing
@testable import VotelyCore

private let start = Date(timeIntervalSince1970: 1_799_000_000)

@Test(arguments: ["1分钟后提醒我喝水", "一分钟后提醒我喝水。", "1 分钟后提心我喝水", "喝水，1分钟后提醒我"])
func realMinutePhrases(_ words: String) throws {
    var draft = Draft(now: start)
    draft.appendSpeech(words, now: start)
    var board = Board()
    let saved = board.save(draft, now: start)
    let id = try #require(saved)
    let drink = try #require(board.note(id))
    let time = start.addingTimeInterval(60)
    #expect(drink.schedule.reminder == time)
    #expect(drink.text == "喝水")
    #expect(board.remindersDue(at: time.addingTimeInterval(-0.1)).isEmpty)
    #expect(board.remindersDue(at: time).map(\.id) == [id])
    #expect(Reminder.upcoming(in: board, now: start).map(\.fire) == [time])
    board.acknowledge(id, fire: start)
    #expect(board.remindersDue(at: time).count == 1)
    board.acknowledge(id, fire: time)
    #expect(board.active.count == 1 && board.remindersDue(at: time).isEmpty)
    let read = try JSONDecoder().decode(Board.self, from: JSONEncoder().encode(board))
    #expect(read == board)
    board.snooze(id, now: time)
    #expect(board.remindersDue(at: time).isEmpty)
    #expect(board.remindersDue(at: time.addingTimeInterval(600)).count == 1)
    board.complete(id, at: time)
    #expect(board.remindersDue(at: time.addingTimeInterval(6000)).isEmpty)
}

@Test func noFalseHomophones() {
    for words in ["这件事让我提心吊胆", "提心我喝水", "如果有空1分钟后提心我喝水", "不用1分钟后提心我喝水"] {
        let result = MandarinTime.parse(words, now: start)
        #expect(result.schedule.anchor == nil)
        #expect(result.text == words)
    }
}

@Test func visibleEdgeScaleAndDeadlineSilence() throws {
    var board = Board()
    for range in [86401, 86400, 3601, 3600, 60, 0, -1] {
        let date = start.addingTimeInterval(TimeInterval(range))
        let expected: Schedule.Urgency = range > 86400 ? .distant : range > 3600 ? .today : range > 0 ? .soon : .expired
        #expect(Schedule(reminder: date).signal(at: start) == expected)
        var draft = Draft(now: start)
        draft.text = "只设截止"
        draft.customSchedule = Schedule(deadline: date)
        #expect(draft.customSchedule?.signal(at: start) == expected)
        #expect(board.save(draft, now: start) != nil)
    }
    #expect(board.remindersDue(at: start.addingTimeInterval(90000)).isEmpty)
    #expect(Reminder.upcoming(in: board, now: start).isEmpty)
    #expect(Schedule().signal(at: start) == .none)
    let both = Schedule(reminder: start.addingTimeInterval(300), deadline: start.addingTimeInterval(90000))
    #expect(both.signal(at: start) == .soon)
    #expect(both.urgency(at: start) == .distant)
}

@Test func previewNumbersSurviveTurningEditingAndRestoring() throws {
    var board = Board()
    var ids: [UUID] = []
    for title in ["第一张","第二张","第三张"] {
        var draft = Draft(now: start)
        draft.text = title
        let saved = board.save(draft, now: start)
        ids.append(try #require(saved))
    }
    board.join(ids[1], onto: ids[2])
    board.join(ids[0], onto: ids[1])
    let first = try #require(board.note(ids[0]))
    let labels = board.pageNumbers(for: first)
    #expect(ids.compactMap { labels[$0] } == [1,2,3])
    board.cycle(first.id)
    #expect(board.pageNumbers(for: first) == labels)
    var edit = Draft(note: board.note(ids[1]), now: start)
    edit.text = "改过的第二张"
    #expect(board.save(edit) == ids[1])
    #expect(board.pageNumbers(for: first) == labels)
    board.complete(ids[1], at: start)
    #expect(board.pageNumbers(for: first)[ids[2]] == 2)
    board.restore(ids[1])
    #expect(board.pageNumbers(for: first) == labels)
    let read = try JSONDecoder().decode(Board.self, from: JSONEncoder().encode(board))
    #expect(read.pageNumbers(for: first) == labels)
}

@Test func simultaneousAndRecurringCardsAreIndependent() throws {
    var board = Board()
    var draft = Draft(now: start)
    draft.text = "走动"
    draft.customSchedule = Schedule(reminder: start)
    draft.customSchedule?.setRepeat(.daily)
    let savedFirst = board.save(draft, now: start)
    let first = try #require(savedFirst)
    draft.text = "另一件事"
    draft.customSchedule = Schedule(reminder: start.addingTimeInterval(15))
    let savedNext = board.save(draft, now: start)
    let next = try #require(savedNext)
    board.join(next, onto: first)
    let later = start.addingTimeInterval(16)
    #expect(board.remindersDue(at: later).map(\.id) == [first, next])
    board.acknowledge(first, fire: start)
    #expect(board.remindersDue(at: later).map(\.id) == [next])
    board.archive(next, at: later)
    #expect(board.remindersDue(at: later).isEmpty)
    let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: later))
    board.advanceRepeats(at: tomorrow)
    #expect(board.remindersDue(at: tomorrow).map(\.id) == [first])
}

@Test func stackSignalsTrackTheEventNamedOnTheEdge() {
    let alarm = start.addingTimeInterval(60)
    let deadline = start.addingTimeInterval(90000)
    var item = Note(text: "提前准备", schedule: Schedule(reminder: alarm, deadline: deadline), now: start)
    #expect(item.showsReminderOnEdge(at: start))
    #expect(item.edgeSignal(at: start) == .soon)
    #expect(item.showsReminderOnEdge(at: alarm))
    #expect(item.edgeSignal(at: alarm) == .expired)
    item.acknowledgedReminder = alarm
    #expect(!item.showsReminderOnEdge(at: alarm))
    #expect(item.edgeSignal(at: alarm) == .distant)
    #expect(item.edgeSignal(at: deadline) == .expired)
    item.schedule = Schedule(reminder: deadline, deadline: alarm)
    #expect(!item.showsReminderOnEdge(at: start))
    #expect(!item.showsReminderOnEdge(at: alarm))
}

@Test func editingInlineOnlyUsesExplicitUnambiguousNewAlarms() throws {
    var note = Note(text: "喝水", now: start)
    var draft = Draft(note: note, now: start)
    for phrase in ["喝水", "明天开会", "提醒我喝水", "9点提醒我喝水", "不用一分钟后提醒我喝水"] {
        draft.text = phrase
        #expect(draft.inlineReminder(for: note, now: start) == nil)
    }
    draft.text = "1分钟后提醒我喝水"
    let parsed = try #require(draft.inlineReminder(for: note, now: start))
    #expect(parsed.text == "喝水")
    #expect(parsed.schedule.reminder == start.addingTimeInterval(60))
    note.schedule = Schedule(deadline: start.addingTimeInterval(3600))
    #expect(draft.inlineReminder(for: note, now: start) == nil)
}
