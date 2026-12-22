import Foundation
import Testing
@testable import VotelyCore

@Test func languageFollowsOrderedPreferencesWithEnglishFallback() {
    #expect(DisplayLanguage.preferred(in: ["zh-Hans-CN", "en-US"]) == .chinese)
    #expect(DisplayLanguage.preferred(in: ["fr", "zh-CN", "en"]) == .chinese)
    #expect(DisplayLanguage.preferred(in: ["en-GB", "zh-Hans"]) == .english)
    #expect(DisplayLanguage.preferred(in: ["fr-FR"]) == .english)
    #expect(DisplayLanguage.preferred(in: []) == .english)
}

@Test func englishCountdownPreservesTimeAndThresholds() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    for (seconds, label) in [(604800.0, "7d"), (90000, "1d 1h"), (86400, "1d"), (5400, "1h 30m"),
                             (3600, "1h"), (600, "10m"), (60, "1m"), (59.1, "60s"), (1, "1s"),
                             (0, "Due"), (-59, "Due"), (-60, "Overdue")] {
        let plan = Schedule(deadline: now.addingTimeInterval(seconds))
        let countdown = try #require(Countdown(note: Note(text: "Trip", schedule: plan), at: now))
        #expect(countdown.label(in: .english) == label)
        #expect(countdown.label(in: .chinese) == countdown.label)
        #expect(countdown.event == plan.deadline)
    }
    #expect(Schedule(deadline: now.addingTimeInterval(-121)).status(at: now, language: .english) == "2m overdue")
    #expect(Schedule(deadline: now.addingTimeInterval(121)).status(at: now, language: .english) == "3m left")
    #expect(Schedule(reminder: now).status(at: now, language: .english) == "Reminder due")
}

@Test func translatingSamplesProtectsDraftsAndPersonalNotes() throws {
    var board = Board()
    let now = Date()
    var personal = Draft(now: now)
    personal.text = Board.examples[0]
    personal.customSchedule = Schedule(reminder: now.addingTimeInterval(900))
    let savedID = board.save(personal)
    let id = try #require(savedID)
    board.showExamples(installation: "a", at: .zero, now: now)
    let samples = board.active.filter { $0.example != nil }
    var edit = Draft(note: samples[0])
    edit.text = "Hello · 你好"
    #expect(board.save(edit) == samples[0].id)
    var draft = Draft(note: samples[1])
    draft.text = "Unfinished"
    board.drafts[draft.key] = draft
    let original = board
    board.localizeExamples(["Voice", "Clock", "Stack"])
    #expect(board.note(id) == original.note(id))
    #expect(board.note(samples[0].id) == original.note(samples[0].id))
    #expect(board.note(samples[1].id) == original.note(samples[1].id))
    #expect(board.note(samples[2].id)?.text == "Stack")
    #expect(board.drafts == original.drafts)
    board.localizeExamples(Board.examples)
    #expect(board == original)
}

@Test func englishTourSchedulesOnlyItsFirstExample() throws {
    var board = Board()
    let now = Date()
    let time = now.addingTimeInterval(600)
    let titles = ["Pick up a parcel", "Buy milk", "Write my weekly report"]
    let preset = try #require(VoiceCapture(exampleTasks: titles, firstReminder: time, now: now))
    let saved = board.insert(preset, at: .zero, now: now)
    #expect(saved.map(\.text) == titles)
    #expect(board.visible.count == 1)
    #expect(saved.compactMap(\.schedule.reminder) == [time])
    #expect(board.undoCapture(saved) == 3)
    #expect(board == Board())
    #expect(VoiceCapture(exampleTasks: [], firstReminder: time, now: now) == nil)
    #expect(VoiceCapture(exampleTasks: [" "], firstReminder: time, now: now) == nil)
    #expect(VoiceCapture(exampleTasks: titles, firstReminder: now, now: now) == nil)
}
