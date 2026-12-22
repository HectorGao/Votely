import Foundation
import Testing
@testable import VotelyCore

private let instant = Date(timeIntervalSince1970: 1_799_300_000)

@Test func guidePreservesUnrelatedWork() throws {
    var board = Board()
    var existing = Draft(now: instant)
    existing.text = "先别修改我"
    let savedID = board.save(existing, now: instant)
    let personalID = try #require(savedID)
    var draft = Draft(now: instant)
    draft.text = "写了一半的草稿"
    draft.splitRows = ["买水", "带钥匙"]
    board.drafts["new"] = draft
    board.drafts[personalID.uuidString] = Draft(note: board.note(personalID), now: instant)
    let before = board
    let voice = VoiceCapture("一分钟后提醒我喝水。", now: instant)
    let created = board.insert(voice, at: .zero, now: instant)
    let note = try #require(created.first)
    #expect(note.text == "喝水")
    #expect(note.schedule.reminder == instant.addingTimeInterval(60))
    #expect(board.drafts == before.drafts)
    #expect(board.remindersDue(at: instant.addingTimeInterval(59)).isEmpty)
    #expect(board.remindersDue(at: instant.addingTimeInterval(60)).first == note)
    board.acknowledge(note.id, fire: instant.addingTimeInterval(60))
    #expect((board.undoCapture(created)) == 1)
    #expect(board == before)
    #expect((board.undoCapture(created)) == 0)
}

@Test(arguments: [
    "十分钟后提醒我取快递，然后买牛奶，最后写周报。",
    "10分钟后提醒我取快递 ，然后买牛奶 ，最后写周报。",
    "十分钟后提醒我取快递然后买牛奶最后写周报",
    "十分钟后提醒我取快递，买牛奶，写周报"
])
func handsFreeOrderedTasks(_ phrase: String) throws {
    var board = Board()
    let capture = VoiceCapture(phrase, now: instant)
    #expect(capture.issue == nil)
    let created = board.insert(capture, at: CGPoint(x: 15, y: 99), now: instant)
    let top = try #require(created.first)
    #expect(top.original == phrase)
    #expect(created.map(\.text) == ["取快递", "买牛奶", "写周报"])
    #expect(created.map(\.stackOrder) == [1, 2, 3])
    #expect(board.members(of: top) == created)
    #expect(board.visible == [top])
    #expect(created.allSatisfy { $0.isTask })
    #expect(created.compactMap(\.schedule.reminder) == [instant.addingTimeInterval(600)])
    #expect((board.undoCapture(created)) == 3)
    #expect(board == Board())
}

@Test func multipleTimesAndPartialUndo() throws {
    var board = Board()
    let capture = VoiceCapture("一分钟后提醒我喝水，然后半小时后提醒我开会，最后写周报", now: instant)
    let created = board.insert(capture, at: .zero, now: instant)
    try #require(created.count == 3)
    #expect(created.compactMap(\.schedule.reminder) == [instant.addingTimeInterval(60), instant.addingTimeInterval(1800)])
    var draft = Draft(note: created[2], now: instant)
    draft.text = "写月报"
    board.drafts[draft.key] = draft
    board.complete(created[1].id, at: instant)
    #expect((board.undoCapture(created)) == 1)
    #expect(board.note(created[0].id) == nil)
    #expect(board.completed.first?.id == created[1].id)
    #expect(board.active.first?.id == created[2].id)
    #expect(board.drafts[draft.key] == draft)
    #expect(Reminder.upcoming(in: board, now: instant).isEmpty)
}

@Test(arguments: ["", "。", "一分钟后提醒我", "五点提醒我买牛奶", "买牛奶，然后五点提醒我取快递",
                  "一分钟后提醒我喝水，然后如果有空再说", "买面包，然后天气不错"])
func uncertainSpeechNeverSchedulesPartOfAList(_ phrase: String) {
    var board = Board()
    let capture = VoiceCapture(phrase, now: instant)
    #expect(capture.issue != nil)
    #expect(board.insert(capture, at: .zero, now: instant).isEmpty)
    #expect(board == Board())
}

@Test func expiredAndEditedCapture() throws {
    var board = Board()
    let capture = VoiceCapture("一分钟后提醒我喝水", now: instant)
    #expect(board.insert(capture, at: .zero, now: instant.addingTimeInterval(61)).isEmpty)
    let created = board.insert(capture, at: .zero, now: instant)
    let first = try #require(created.first)
    board.snooze(first.id, now: instant)
    #expect((board.undoCapture(created)) == 0)
    #expect(board.active.first?.schedule.reminder != first.schedule.reminder)
    #expect(VoiceCapture("买牛奶、面包和水果", now: instant).count == 1)
}
