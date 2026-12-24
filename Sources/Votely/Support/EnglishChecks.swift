#if DEBUG
import AppKit
import UserNotifications
import VotelyCore

/// Exercises both languages on the same live windows and a temporary board.
/// The English tour uses a real one-minute alarm, not a simulated clock.
@MainActor final class EnglishChecks {
    let app: Workspace
    let windows: WindowManager
    var report = ""

    init(app: Workspace, windows: WindowManager) {
        self.app = app
        self.windows = windows
    }

    private func check(_ value: Bool, _ name: String) throws {
        guard value else { throw Smoke.Failure(description: name) }
        report += "OK  \(name)\n"
    }

    func run(create: (String, Schedule?) throws -> UUID,
             snap: (NSWindow?, String, Int) async throws -> Void,
             click: (NSWindow, CGFloat, CGFloat, Int) async throws -> Void,
             key: (Panel, UInt16, String, NSEvent.ModifierFlags) throws -> Void) async throws {
        let preference = UserDefaults.standard.string(forKey: LanguageChoice.preferenceKey)
        windows.openAfterLaunch()
        guard let tour = windows.guideWindow else { throw Smoke.Failure(description: "tour missing") }
        let session = tour.session
        let initial = app.board
        try check(initial.active.map(\.text) == Board.examples, "three Chinese samples at launch")
        try check(LanguageChoice.system.resolve(preferred: ["en-GB", "zh-Hans"]) == .english &&
                  LanguageChoice.chinese.resolve(preferred: ["en"]) == .chinese &&
                  LanguageChoice.english.resolve(preferred: ["zh-Hans"]) == .english,
                  "manual choices override the system preference in either direction")
        app.setLanguage(.english)
        try check(tour.title == "Votely Tour" && L("设置…") == "Settings…" &&
                  windows.statusIcon?.accessibilityDescription == "Votely Notes", "menus and tour switch in place")
        try check(app.board.active.map(\.id) == initial.active.map(\.id) &&
                  app.board.active.allSatisfy { $0.title.first?.isASCII == true }, "same sample IDs, English titles")
        try await snap(tour, "guide", 410)
        try await click(tour, 533, 232, 1)
        try await snap(tour, "guide-permission", 380)
        try check(app.voice.remedy == .microphone && app.voice.message?.contains("System Settings") == true
                  && app.board.active.count == 3, "English mic recovery leaves the board unchanged")
        try await click(tour, 540, 310, 1)
        try check(session.editing, "Type It switches to text without microphone access")
        session.input = "五点提醒我开会"
        try await Task.sleep(for: .milliseconds(220))
        try await click(tour, 640, 355, 1)
        try check(session.issue == "Specify AM or PM." && app.board.active.count == 3,
                  "ambiguous Mandarin input asks for clarification in English")
        app.setLanguage(.chinese)
        try check(session.issue == "请说清上午或下午。" && session.input == "五点提醒我开会",
                  "language changes refresh an existing warning without altering input")
        app.setLanguage(.english)
        try await snap(tour, "guide-review", 270)
        try check(session.issue == "Specify AM or PM.", "warning remains visible after switching back")
        session.input = ""
        session.toggleText()
        try await Task.sleep(for: .milliseconds(300))
        try await click(tour, 490, 341, 1)
        guard let water = session.receipt.first, let fire = water.schedule.reminder, let request = Reminder(water) else {
            throw Smoke.Failure(description: "one-minute example did not create a reminder")
        }
        try check(water.text == "Drink water" && abs(fire.timeIntervalSince(water.createdAt) - 60) < 1,
                  "English example creates a one-minute note")
        let english = try Alerts.request(for: request, delay: 60)
        try check(english.content.title == "Votely · Reminder" && english.content.body == water.text,
                  "English macOS notification title and verbatim body")
        try await snap(tour, "guide-saved", 420)
        try await click(tour, 680, 451, 1)
        try await snap(tour, "guide-list", 330)
        try await click(tour, 490, 341, 1)
        let batch = session.receipt
        try check(batch.map(\.text) == ["Pick up a parcel", "Buy milk", "Write my weekly report"] &&
                  batch.compactMap(\.schedule.reminder).count == 1 &&
                  abs((batch.first?.schedule.reminder ?? .distantPast).timeIntervalSinceNow - 600) < 2,
                  "English preset creates an ordered stack with one ten-minute reminder")
        try await snap(tour, "guide-split", 450)
        app.appearance = "dark"
        try await snap(tour, "guide-split-dark", 340)
        app.appearance = "light"
        session.undo()
        try check(app.board.active.count == 4 && app.board.note(water.id) == water, "undo leaves previous alarm intact")
        session.move(1)
        try await snap(tour, "guide-stack", 350)
        session.move(1)
        try await snap(tour, "guide-menu", 350)
        tour.close()
        try await snap(windows.cards[initial.active[0].id], "samples", 350)
        app.hideExamples()
        let now = Date()
        let week = try create("Plan the trip\nCompare train times and book a seat by the window.",
                              Schedule(deadline: now.addingTimeInterval(604800)))
        let day = try create("Check the itinerary", Schedule(deadline: now.addingTimeInterval(86400)))
        let parcel = try create("Pick up a parcel", Schedule(reminder: now.addingTimeInterval(600)))
        app.stack(day, onto: parcel)
        app.stack(week, onto: day)
        app.tick(now)
        guard let panel = windows.cards[week] else { throw Smoke.Failure(description: "stack missing") }
        try await snap(panel, "desktop-light", 500)
        app.appearance = "dark"
        try await snap(panel, "desktop-dark", 320)
        app.appearance = "light"
        app.setFocus(week)
        try await snap(panel, "focus", 270)
        app.setFocus(nil)
        app.showList()
        try await snap(windows.hub, "library", 300)
        app.toggleFloat(day)
        try check(app.board.pinExceptions == 1 && windows.cards[day]?.level == WindowManager.desktop,
                  "one exception has a desktop window")
        try await snap(windows.hub, "pins-mixed", 300)
        app.toggleAllPins()
        try check(!app.hasPinExceptions && windows.cards[week]?.level == .floating, "restore pins from overview")
        app.updateService = UpdateService(workspace: app)
        try await click(windows.hub, 350, 73, 1)
        guard let settings = windows.settingsWindow, settings.isVisible else {
            throw Smoke.Failure(description: "settings did not open")
        }
        try await snap(settings, "settings", 300)
        let before = app.board
        app.setLanguage(.chinese)
        try await snap(settings, "settings-zh", 280)
        let chinese = try Alerts.request(for: request, delay: 60)
        try check(settings.title == "Votely 设置" && panel.title == "Votely 便签" && chinese.content.title == "Votely · 提醒"
                  && chinese.content.body == water.text && english.identifier == chinese.identifier,
                  "switch keeps notification identity, text and panel identity")
        app.setLanguage(.english)
        try check(settings.title == "Votely Settings" && panel.title == "Votely Notes" && before == app.board,
                  "round trip preserves the entire board")
        try await snap(settings, "settings-again", 260)
        try await click(settings, 88, 153, 1)
        try await snap(settings, "settings-time", 260)
        try await click(settings, 88, 195, 1)
        try await snap(settings, "shortcuts", 260)
        try await click(settings, 88, 235, 1)
        try await snap(settings, "updates", 260)
        settings.orderOut(nil)

        let work = try create("Send the weekly report", Schedule(reminder: now.addingTimeInterval(4500),
                                                                 deadline: now.addingTimeInterval(5400)))
        guard let card = windows.cards[work] else { throw Smoke.Failure(description: "missing note") }
        let early = MandarinTime.parse("发报价单，明天下午五点之前提醒我。", now: now)
        try check(Stamp.lead(early.schedule, now: now) == "15 min before Tomorrow 17:00",
                  "reminder lead uses English argument order")
        try await click(card, 288, 26, 1)
        try check(app.inlineEditor?.timing == true, "desktop clock opens on the note")
        try await snap(card, "paper-clock", 420)
        for rule in RepeatRule.allCases {
            app.inlineEditor?.setRepeat(rule, now: Date())
            try await snap(card, "paper-" + rule.rawValue, 175)
        }
        try key(card, 53, "\u{1b}", [])
        app.compose(work, timing: true)
        try await snap(windows.hub, "time", 280)
        for rule in RepeatRule.allCases {
            app.editor.setRepeat(rule, now: Date())
            try await snap(windows.hub, "menu-" + rule.rawValue, 200)
        }
        app.discard()
        app.compose()
        try await snap(windows.hub, "new", 220)
        app.editor.type("Review the agenda\nShare a copy with Sam")
        app.editor.beginSplit()
        try await snap(windows.hub, "split", 260)
        app.discard()
        app.compose()
        let year = Calendar.current.component(.year, from: Date()) + 1
        app.editor.type("\(year)-01-08 Present the slides")
        let dayOfReport = Calendar.current.date(from: DateComponents(year: year, month: 1, day: 8, hour: 9))!
        try check(app.editor.parsed.text == "Present the slides" && app.editor.schedule.reminder == dayOfReport &&
                  app.editor.schedule.allDay, "ISO date and typed English task show the calendar preview")
        try await snap(windows.hub, "typed-preview", 260)
        app.discard()
        app.complete(work)
        app.showList(.completed)
        try await snap(windows.hub, "completed", 300)
        app.hide()
        let personal = try create("我的便签 · Keep 50% of this text", nil)
        app.compose()
        app.editor.type("我的草稿 · Untitled")
        app.hide()
        let saved = app.board
        app.setLanguage(.chinese)
        app.setLanguage(.english)
        try check(saved == app.board && app.board.note(personal)?.text == "我的便签 · Keep 50% of this text"
                  && app.board.drafts["new"]?.text == "我的草稿 · Untitled",
                  "mixed-language personal notes, drafts and reminders are never translated")
        try check(UserDefaults.standard.string(forKey: LanguageChoice.preferenceKey) == preference,
                  "QA did not write a language preference")
        app.setDesktopHidden(true)
        try check(!windows.reminderPanel.isVisible && Date() < fire, "no early alarm")
        while !windows.reminderPanel.isVisible && Date() < fire.addingTimeInterval(3) {
            try await Task.sleep(for: .milliseconds(60))
        }
        let elapsed = Date().timeIntervalSince(water.createdAt)
        try check(windows.reminderPanel.isVisible && windows.reminderPanel.title == "Votely Reminder"
                  && app.board.remindersDue(at: Date()).map(\.id) == [water.id] && Date() >= fire && elapsed < 63,
                  "English reminder appeared while hidden after \(String(format: "%.2f", elapsed)) seconds")
        try await snap(windows.reminderPanel, "reminder", 200)
        try await click(windows.reminderPanel, 305, windows.reminderPanel.frame.height - 30, 1)
        try check(!windows.reminderPanel.isVisible && app.board.note(water.id)?.isCompleted == true,
                  "Done on the English reminder completes just the due task")
        let alarm = Date().addingTimeInterval(2)
        var daily = Schedule(reminder: alarm, deadline: alarm.addingTimeInterval(300))
        daily.setRepeat(.daily)
        let repeatID = try create("Check the daily plan", daily)
        while !windows.reminderPanel.isVisible && Date() < alarm.addingTimeInterval(3) {
            try await Task.sleep(for: .milliseconds(60))
        }
        try await snap(windows.reminderPanel, "reminder-daily", 180)
        try await click(windows.reminderPanel, 165, windows.reminderPanel.frame.height - 30, 1)
        let snoozed = app.board.note(repeatID)?.schedule
        try check(snoozed?.regularReminder == alarm && snoozed?.repetition == .daily
                  && abs((snoozed?.reminder ?? .distantPast).timeIntervalSinceNow - 600) < 2
                  && !windows.reminderPanel.isVisible, "Snooze postpones this occurrence only")
        try check(try app.file.read() == app.board, "all changes round-trip to the isolated board")
    }
}
#endif
