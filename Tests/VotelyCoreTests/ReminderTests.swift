import Foundation
import Testing
@testable import VotelyCore

@Test func replacementAndCancellation() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var board = Board()
    var draft = Draft(now: now)
    draft.text = "发稿"
    let due = now.addingTimeInterval(300)
    draft.customSchedule = Schedule(deadline: due)
    let saved = board.save(draft, now: now)
    let id = try #require(saved)
    #expect(Reminder.upcoming(in: board, now: now).isEmpty)
    board.setSchedule(Schedule(reminder: now.addingTimeInterval(60), deadline: due), for: id)
    let first = try #require(Reminder.upcoming(in: board, now: now).first)
    #expect(first.lateIfSnoozed)
    let pending = [first.identifier:first]
    #expect(ReminderPlan(desired: [first], pending: pending).schedule.isEmpty)
    board.snooze(id, now: now)
    let snoozed = Reminder.upcoming(in: board, now: now)
    let replacement = ReminderPlan(desired: snoozed, pending: pending)
    #expect(replacement.remove.isEmpty)
    #expect(replacement.schedule.count == 1)
    #expect(replacement.schedule.first?.identifier == first.identifier)
    #expect(replacement.schedule.first?.deadline == due)
    board.archive(id, at:now)
    let closed = ReminderPlan(desired: Reminder.upcoming(in: board, now: now), pending: pending)
    #expect(closed.remove == [first.identifier])
    board.restore(id)
    #expect(Reminder.upcoming(in: board, now: now) == snoozed)
    #expect(Reminder.upcoming(in: board, now: now.addingTimeInterval(601)).isEmpty)
}
