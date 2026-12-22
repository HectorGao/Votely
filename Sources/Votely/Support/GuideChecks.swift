#if DEBUG
import AppKit
import VotelyCore

@MainActor final class GuideChecks {
    let app: Workspace
    let windows: WindowManager
    let folder: URL
    var report = ""

    init(app: Workspace, windows: WindowManager, folder: URL) {
        self.app = app
        self.windows = windows
        self.folder = folder
    }

    private func check(_ condition: Bool, _ name: String) throws {
        guard condition else { throw Smoke.Failure(description: name) }
        report += "OK  \(name)\n"
    }

    private func wait(for phase: VoiceSession.Phase) async throws {
        let end = Date().addingTimeInterval(12)
        while app.voice.phase != phase && Date() < end {
            if app.voice.phase == .ready && app.voice.message != nil { break }
            try await Task.sleep(for: .milliseconds(40))
        }
        try check(app.voice.phase == phase, "speech state \(phase) \(app.voice.message ?? "")")
    }

    func run(snap: (NSWindow?, String, Int) async throws -> Void,
             click: (NSWindow, CGFloat, CGFloat, Int) async throws -> Void,
             wheel: (NSWindow, Int32, Bool) throws -> Void) async throws {
        app.compose()
        app.editor.type("保留这份未写完的草稿")
        app.hide()
        let draft = app.board.drafts["new"]
        windows.openAfterLaunch()
        guard let window = windows.guideWindow else { throw Smoke.Failure(description: "first launch") }
        let guide = window.session
        let baseline = app.board
        try check(guide.step == .reminder && !guide.busy && windows.cards.isEmpty && !windows.hub.isVisible &&
                  baseline.active.count == 3 && !app.canRestartForUpdate, "launch shows the guide before examples")
        windows.showGuide()
        try check(windows.guideWindow === window, "guide has one owner")
        try await snap(window, "guide", 400)
        app.appearance = "dark"
        try await snap(window, "guide-dark", 320)
        app.appearance = "light"
        let minute = folder.appendingPathComponent("minute.aiff")
        let list = folder.appendingPathComponent("list.aiff")
        let audio = FileManager.default.fileExists(atPath: minute.path)

        try await click(window, 533, 232, 1)
        try await wait(for: .ready)
        try check(app.voice.message != nil && !windows.hub.isVisible && app.board == baseline,
                  "unavailable mic stays in the guide and creates no reminder")
        let canSpeak = audio && app.voice.remedy != .model && FileManager.default.fileExists(atPath: list.path)
        try await snap(window, "guide-permission", 280)
        try await click(window, 539, 323, 1)
        try check(guide.editing, "switch to text after denied access")
        guide.input = "五点提醒我开会"
        try await snap(window, "guide-text", 320)
        try await click(window, 644, 355, 1)
        try check(guide.issue != nil && app.board == baseline && !windows.hub.isVisible,
                  "ambiguous time stays editable without creating a false alarm")
        try await snap(window, "guide-review", 180)
        guide.input = "十五分钟后提醒我泡茶"
        try await click(window, 644, 355, 1)
        try check(guide.receipt.first?.text == "泡茶" && app.board.active.count == 4,
                  "text fallback uses the same parser")
        try await click(window, 532, 361, 1)
        try check(app.board == baseline, "undo inside the guide cancels the reminder and preserves the draft")
        try await click(window, 492, 342, 1)
        try check(guide.receipt.count == 1 && guide.receipt.first?.text == "喝水", "example button creates a real card")
        guide.undo()
        try await Task.sleep(for: .milliseconds(300))
        if canSpeak {
            app.voice.testSource = .audio(minute)
            try await click(window, 533, 232, 1)
            try await wait(for: .listening)
            try check(windows.statusIcon?.accessibilityDescription == VotelySymbol.State.recording.description &&
                      !windows.hub.isVisible && !app.canRestartForUpdate, "guide recording owns the menu indicator")
            try await snap(window, "guide-speaking", 220)
            try await click(window, 533, 232, 1)
            try await wait(for: .ready)
            report += "Synthetic speech: \(guide.input)\n"
        } else {
            report += "SKIP  missing local speech assets, using transcripts\n"
            guide.receive("一分钟后提醒我喝水", final: true)
        }
        guard let drink = guide.receipt.first, let fire = drink.schedule.reminder else {
            throw Smoke.Failure(description: "missing guide alarm \(guide.input) \(guide.issue ?? "")")
        }
        try check(drink.text == "喝水" && abs(fire.timeIntervalSince(drink.createdAt) - 60) < 0.9 &&
                  windows.cards[drink.id]?.isVisible == true && app.board.drafts["new"] == draft, "one-minute voice → pinned task")
        guide.receive(guide.input, final: true)
        try check(app.board.active.count == 4, "late duplicate transcription ignored")
        try await snap(window, "guide-saved", 400)
        try await click(window, 678, 451, 1)
        try check(guide.step == .split, "next button advances to multiple tasks")
        try await snap(window, "guide-list", 380)
        app.voice.onResult?("取快递然后买牛奶", false)
        try check(guide.editing && guide.receipt.isEmpty && app.board.active.count == 4 &&
                  app.board.drafts["new"] == draft, "interrupted speech is not stored")
        guide.toggleText()
        if canSpeak {
            app.voice.testSource = .audio(list)
            app.shortcut(.voice, pressed: true)
            try await wait(for: .listening)
            app.shortcut(.voice, pressed: false)
            try await wait(for: .ready)
            report += "Synthetic speech: \(guide.input)\n"
        } else { guide.receive(GuideStep.split.example!, final: true) }
        let stack = guide.receipt
        guard let first = stack.first else { throw Smoke.Failure(description: "no split \(guide.input) \(guide.issue ?? "")") }
        try check(stack.map(\.text) == ["取快递", "买牛奶", "写周报"] && app.board.members(of: first) == stack &&
                  stack.compactMap(\.schedule.reminder).count == 1 &&
                  abs((first.schedule.reminder ?? .distantPast).timeIntervalSince(first.createdAt) - 600) < 0.9,
                  "one utterance creates three sheets in order, with only one scheduled alarm")
        try check(try app.file.read() == app.board && windows.cards[first.id]?.isVisible == true,
                  "both voice examples are on disk and on the desktop")
        try await snap(window, "guide-split", 460)
        app.appearance = "dark"
        try await snap(window, "guide-split-dark", 330)
        app.appearance = "light"
        try await click(window, 678, 451, 1)
        try await snap(window, "guide-stack", 350)
        try wheel(window, -1, false)
        try check(guide.stackPage == 1, "a wheel tick turns the training stack")
        try await click(window, 486, 258, 1)
        try check(guide.stackPage == 2, "click the exposed sheet to bring it forward")
        try await snap(window, "guide-urgent", 360)
        try await click(window, 678, 451, 1)
        try await snap(window, "guide-menu", 400)
        try await click(window, 446, 238, 1)
        try check(guide.sampleDone, "complete the practice card")
        try await snap(window, "guide-demo-done", 260)
        try await click(window, 580, 144, 1)
        try check(guide.sampleHidden, "the mini menu bar tucks away the practice card")
        try await snap(window, "guide-demo-hidden", 400)
        try await click(window, 580, 144, 1)
        try check(!guide.sampleHidden && guide.sampleDone, "restore the practice card with its state")
        try check(app.board.active.count == 7 && !app.desktopHidden && app.board.completed.isEmpty,
                  "practice pages leave live cards and preferences alone")
        guide.move(-2)
        try check(guide.receipt == stack, "back navigation restores the receipt, never duplicates")
        guide.undo()
        try check(app.board.active.count == 4 && app.board.drafts["new"] == draft &&
                  Reminder.upcoming(in: app.board, now: Date()).map(\.id) == [drink.id],
                  "group undo removes exactly the new three cards and their alarm")
        if canSpeak {
            app.voice.testSource = .audio(list)
            guide.record()
            try await wait(for: .listening)
            window.close()
        } else { window.close() }
        try check(app.voice.phase == .ready && windows.guideWindow == nil && windows.cards.count == 2 &&
                  windows.hub.isVisible && app.editor.draft == draft, "closing cancels the mic, reveals examples and resumes the draft")
        app.hide()
        windows.openAfterLaunch()
        try check(windows.guideWindow == nil && app.board.active.count == 4, "same installation does not repeat onboarding")
        windows.showSettings()
        try await snap(windows.settingsWindow, "settings", 360)
        if let settings = windows.settingsWindow { try await click(settings, 232, 383, 1) }
        try check(windows.guideWindow?.isVisible == true && windows.settingsWindow?.isVisible == false, "replay from Settings")
        if let replay = windows.guideWindow { try await click(replay, 55, 450, 1) }
        try check(windows.guideWindow == nil && app.board.active.count == 4, "skip preserves real tasks")
        app.setDesktopHidden(true)
        windows.showGuide()
        try check(!windows.reminderPanel.isVisible && Date() < fire && app.desktopHidden, "no early guide alarm")
        while !windows.reminderPanel.isVisible && Date() < fire.addingTimeInterval(3) {
            try await Task.sleep(for: .milliseconds(50))
        }
        let elapsed = Date().timeIntervalSince(drink.createdAt)
        try check(windows.reminderPanel.isVisible && Date() >= fire && elapsed < 63 &&
                  windows.reminderPanel.level.rawValue > window.level.rawValue &&
                  app.board.remindersDue(at: Date()).map(\.id) == [drink.id],
                  "real guide alarm above onboarding with hidden desktop after \(String(format: "%.2f", elapsed)) seconds")
        try await snap(windows.reminderPanel, "guide-minute", 180)
        app.acknowledge(drink.id, fire: fire)
        windows.guideWindow?.close()
        let final = try app.file.read()
        try check(!windows.reminderPanel.isVisible && final.drafts["new"] == draft && final.remindersDue(at: Date()).isEmpty &&
                  final.note(drink.id)?.active == true && app.desktopHidden, "acknowledge persisted, original draft and visibility intact")
    }
}
#endif
