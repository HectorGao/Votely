import Foundation
import Testing
@testable import VotelyCore

@Test func deleteOnlyCompletedAndUndoWithDraft() throws {
    let date = Date()
    var board = Board()
    var draft = Draft(now: date)
    draft.text = "This note"
    let doneResult = board.save(draft)
    let done = try #require(doneResult)
    let archivedResult = board.save(draft)
    let archived = try #require(archivedResult)
    let activeResult = board.save(draft)
    let active = try #require(activeResult)
    board.archive(archived, at: date)
    board.complete(done, at: date)
    var unfinished = Draft(note: board.note(done))
    unfinished.text = "Pending changes"
    board.drafts[unfinished.key] = unfinished
    let before = board
    let skippedArchived = board.deleteCompleted(archived)
    #expect(skippedArchived == nil)
    let skippedActive = board.deleteCompleted(active)
    #expect(skippedActive == nil)
    let skippedUUID = board.deleteCompleted(UUID())
    #expect(skippedUUID == nil)
    #expect(board == before)
    let removedResult = board.deleteCompleted(done)
    let removed = try #require(removedResult)
    #expect(board.drafts[unfinished.key] == nil)
    let skippedDone = board.deleteCompleted(done)
    #expect(skippedDone == nil)
    #expect(board.completed.isEmpty)
    let reopened = try JSONDecoder().decode(Board.self, from: JSONEncoder().encode(board))
    #expect(reopened == board && reopened.note(done) == nil)
    board.undoDeletion(removed)
    board.undoDeletion(removed)
    #expect(board == before)
}

@Test func deletingOneOccurrenceKeepsFutureAndHistoryIndependent() throws {
    let now = Date()
    var board = Board()
    var draft = Draft(now: now)
    draft.text = "Daily review"
    draft.customSchedule = Schedule(reminder: now.addingTimeInterval(3600))
    draft.customSchedule?.setRepeat(.daily)
    let firstResult = board.save(draft)
    let first = try #require(firstResult)
    board.complete(first, at: now)
    let second = try #require(board.active.first)
    board.complete(second.id, at: now.addingTimeInterval(86400))
    let future = try #require(board.active.first)
    let deletedResult = board.deleteCompleted(second.id)
    let deleted = try #require(deletedResult)
    #expect(board.active == [future])
    board.restore(first)
    #expect(board.note(first)?.schedule.repetition == nil)
    #expect(board.active.filter { $0.schedule.repetition != nil } == [future])
    board.snooze(future.id, now: now)
    let changed = board.active
    board.undoDeletion(deleted)
    #expect(board.active == changed)
    #expect(board.completed.map(\.id) == [second.id])
}
