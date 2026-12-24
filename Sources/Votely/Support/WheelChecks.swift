#if DEBUG
import AppKit
import VotelyCore

/// Drive the two real time editors in the isolated Checks app. Use the
/// rendered fields' frames so the test also exercises scaled papers.
@MainActor
final class WheelChecks {
    let app: Workspace
    let windows: WindowManager
    var report = ""

    init(app: Workspace, windows: WindowManager) {
        self.app = app
        self.windows = windows
    }

    private func check(_ value: Bool, _ message: String) throws {
        guard value else { throw Smoke.Failure(description: message) }
        report += "OK  \(message)\n"
    }

    private func point(_ panel: Panel, _ title: String, _ part: Calendar.Component) throws -> CGPoint {
        func find(_ view: NSView) -> ScheduleField.Field? {
            if let field = view as? ScheduleField.Field, field.title == L(title), field.part == part { return field }
            for child in view.subviews {
                if let found = find(child) { return found }
            }
            return nil
        }
        guard let root = panel.contentView, let field = find(root) else {
            throw Smoke.Failure(description: "missing \(title) date picker")
        }
        return field.convert(CGPoint(x: field.bounds.midX, y: field.bounds.midY), to: nil)
    }

    private func roll(_ panel: Panel, _ point: CGPoint, _ amount: Int32, precise: Bool = false,
                      momentum: Bool = false, command: Bool = false) throws {
        guard let screen = NSScreen.screens.first,
              let cg = CGEvent(scrollWheelEvent2Source: nil, units: precise ? .pixel : .line,
                               wheelCount: 1, wheel1: amount, wheel2: 0, wheel3: 0) else {
            throw Smoke.Failure(description: "cannot create wheel event")
        }
        // An NSEvent created from a CGEvent has no associated window. Supply
        // window-local coordinates, and dispatch to this test panel alone.
        cg.location = CGPoint(x: point.x, y: screen.frame.maxY - point.y)
        cg.flags = command ? .maskCommand : []
        if momentum { cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 1) }
        guard let event = NSEvent(cgEvent: cg), event.hasPreciseScrollingDeltas == precise,
              event.momentumPhase.isEmpty != momentum else { throw Smoke.Failure(description: "wheel conversion") }
        // The checks run in nonactivating panels alongside other apps. A
        // background scroll must leave both values untouched. Restore our test
        // window only when focus left the checks app, never across its panels.
        if !panel.isKeyWindow && NSApp.keyWindow == nil {
            let editor = panel === windows.hub ? app.editor : app.inlineEditor
            let before = editor?.schedule
            panel.sendEvent(event)
            try check(editor?.schedule == before, "an unfocused clock ignores the wheel")
            panel.makeKey()
        }
        guard panel.isKeyWindow else { throw Smoke.Failure(description: "clock lost keyboard focus") }
        panel.sendEvent(event)
    }

    func run(create: (String, Schedule?) throws -> UUID,
             snap: (NSWindow?, String, Int) async throws -> Void,
             click: (NSWindow, CGFloat, CGFloat, Int) async throws -> Void,
             key: (Panel, UInt16, String, NSEvent.ModifierFlags) throws -> Void) async throws {
        let cal = Calendar.current
        let year = cal.component(.year, from: Date())
        let leap = (year + 4) / 4 * 4
        let start = cal.date(from: DateComponents(year: leap, month: 1, day: 31, hour: 23, minute: 59, second: 27))!
        let due = cal.date(byAdding: .year, value: 3, to: start)!
        let under = try create("整理会议纪要", nil)
        let id = try create("核对行程", Schedule(reminder: start, deadline: due))
        app.stack(id, onto: under)
        try await Task.sleep(for: .milliseconds(480))
        guard let card = windows.cards[id] else { throw Smoke.Failure(description: "missing stack") }
        let original = app.board
        try await click(card, 288, 26, 1)
        try await snap(card, "wheel-start", 350)
        guard let local = app.inlineEditor else { throw Smoke.Failure(description: "missing paper clock") }
        let minute = try point(card, "提醒我", .minute)
        try roll(card, minute, 1)
        try check(local.schedule.reminder == start && card.turnPage == nil, "hover alone cannot change time or flip the stack")

        func exercise(_ panel: Panel, _ editor: Editor, _ title: String) async throws {
            let reminder = title == "提醒我"
            func value() -> Date? { reminder ? editor.schedule.reminder : editor.schedule.deadline }
            let other = reminder ? editor.schedule.deadline : editor.schedule.reminder
            for part: Calendar.Component in [.minute, .hour, .minute, .day, .month, .year] {
                let p = try point(panel, title, part)
                try await click(panel, p.x, panel.frame.height - p.y, 1)
                guard let initial = value() else { throw Smoke.Failure(description: "missing \(title) value") }
                var offset = 0
                for step in part == .month ? [1, 1, -1, -1] : [1, -1] {
                    offset += step
                    guard let expected = cal.date(byAdding: part, value: offset, to: initial) else {
                        throw Smoke.Failure(description: "cannot calculate \(part) for \(initial)")
                    }
                    try roll(panel, p, Int32(step))
                    try await Task.sleep(for: .milliseconds(45))
                    if value() != expected {
                        report += "Got \(String(describing: value())) at \(p), firstResponder \(String(describing:panel.firstResponder))\n"
                        try await snap(panel, "failure", 10)
                    }
                    try check(value() == expected, "\(title) \(part) \(step) to \(expected)")
                }
            }
            try check((reminder ? editor.schedule.deadline : editor.schedule.reminder) == other, "\(title) preserves the other row")
        }
        try await exercise(card, local, "提醒我")
        try await exercise(card, local, "最晚完成")
        try await click(card, minute.x, card.frame.height - minute.y, 1)
        let value = local.schedule.reminder!
        let otherDeadline = local.schedule.deadline
        try roll(card, minute, 1, command: true)
        try roll(card, minute, 12, precise: true)
        try check(local.schedule.reminder == value, "modifier and light trackpad motion ignored")
        try roll(card, minute, 12, precise: true)
        try roll(card, minute, 50, precise: true, momentum: true)
        try roll(card, try point(card, "最晚完成", .minute), -1)
        try check(local.schedule.reminder == value.addingTimeInterval(60) && local.schedule.deadline == otherDeadline,
                  "one deliberate trackpad step, no inertia and no cross-row edits")
        try await snap(card, "wheel-paper", 260)
        try key(card, 126, "\u{f700}", [.function, .numericPad])
        try check(local.schedule.reminder == value.addingTimeInterval(120), "keyboard arrow still edits the selected minute")
        try key(card, 21, "4", [])
        try key(card, 23, "5", [])
        try check(cal.component(.minute, from: local.schedule.reminder!) == 45, "typing two digits still edits minutes")
        let monday = cal.nextDate(after: start, matching: DateComponents(weekday: 2), matchingPolicy: .nextTime)!
        local.setReminder(monday)
        local.setRepeat(.weekdays, now: Date())
        try await Task.sleep(for: .milliseconds(130))
        try await click(card, minute.x, card.frame.height - minute.y, 1)
        try roll(card, minute, -1)
        let friday = cal.date(byAdding: .day, value: -2, to: monday.addingTimeInterval(-60))
        try check(local.schedule.reminder == friday && local.schedule.deadline == otherDeadline,
                  "stepping back a minute from Monday midnight reaches Friday evening")
        for _ in 0..<8 { try roll(card, minute, 1) }
        try check(local.schedule.reminder == monday.addingTimeInterval(7 * 60) && local.schedule.repetition == .weekdays,
                  "eight rapid ticks cross the weekend without losing a step or repeat rule")
        local.setRepeat(nil, now: Date())
        let tomorrow = cal.startOfDay(for: cal.date(byAdding: .day, value: 1, to: Date())!)
        let meeting = cal.date(bySettingHour: 10, minute: 30, second: 0, of: tomorrow)!
        local.setDeadline(meeting, allDay: false)
        local.setReminder(meeting.addingTimeInterval(-16 * 60))
        try await Task.sleep(for: .milliseconds(150))
        try roll(card, minute, 1)
        try check(local.schedule.reminder == meeting.addingTimeInterval(-15 * 60), "selection survives a clock refresh")
        try await snap(card, "wheel-example", 300)
        app.appearance = "dark"
        try await snap(card, "wheel-dark", 165)
        app.appearance = "light"
        try key(card, 53, "\u{1b}", [])
        try check(app.inlineEditor == nil && app.board == original, "Escape restores both times and original stack order")
        try await Task.sleep(for: .milliseconds(450))

        app.compose(id)
        let hub = windows.hub
        hub.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(210))
        try await click(hub, 68, hub.frame.height - 32, 1)
        try await snap(hub, "wheel-hub", 230)
        try check(app.editor.timing && hub.isKeyWindow, "menu clock opens and owns focus")
        try await exercise(hub, app.editor, "提醒我")
        try await exercise(hub, app.editor, "最晚完成")
        let beforeSelection = app.editor.schedule.reminder!
        let calPoint = try point(hub, "提醒我", .day)
        try await click(hub, calPoint.x, hub.frame.height - calPoint.y, 2)
        try await Task.sleep(for: .milliseconds(300))
        guard let popup = hub.childWindows?.first(where: { $0.isVisible }) else {
            throw Smoke.Failure(description: "no calendar in menu editor")
        }
        try await click(popup, popup.frame.width * 0.51, popup.frame.height * 0.55, 1)
        try await Task.sleep(for: .milliseconds(300))
        let afterSelection = app.editor.schedule.reminder!
        let clock: Set<Calendar.Component> = [.hour, .minute, .second]
        try check(hub.isVisible && !popup.isVisible && beforeSelection != afterSelection &&
                  cal.dateComponents(clock, from: beforeSelection) == cal.dateComponents(clock, from: afterSelection),
                  "picking a date closes just the calendar and preserves the time")
        let deadline = try point(hub, "最晚完成", .minute)
        try await click(hub, deadline.x, hub.frame.height - deadline.y + 33, 1)
        try await snap(hub, "wheel-date", 150)
        try check(app.editor.schedule.allDay, "calendar-only deadline enabled")
        let day = try point(hub, "最晚完成", .day)
        try await click(hub, day.x, hub.frame.height - day.y, 1)
        let midnight = app.editor.schedule.deadline!
        try roll(hub, day, 1)
        let changed = app.editor.schedule
        try check(changed.deadline == cal.date(byAdding: .day, value: 1, to: midnight) && changed.allDay,
                  "date-only scroll preserves the exclusive midnight deadline")
        try key(hub, 36, "\r", [.command])
        try check(try app.file.read().note(id)?.schedule == changed && !hub.isVisible, "menu save persists exact times")

        // Force a scrolling form on a short display, then save an alarm
        // moved one minute earlier. Wait for the real in-app reminder.
        app.paperSize.testVisibleHeight = 560
        app.paperSize.set(1.5)
        try await Task.sleep(for: .milliseconds(420))
        try await click(card, 288 * 1.5, 26 * 1.5, 1)
        try await snap(card, "wheel-large", 400)
        guard let large = app.inlineEditor else { throw Smoke.Failure(description: "no enlarged clock") }
        let fire = Date(timeIntervalSince1970: ceil(Date().timeIntervalSince1970) + 5)
        large.setReminder(fire.addingTimeInterval(60))
        try await Task.sleep(for: .milliseconds(180))
        let time = try point(card, "提醒我", .minute)
        try await click(card, time.x, card.frame.height - time.y, 1)
        try roll(card, time, -1)
        try check(large.schedule.reminder == fire && windows.cards[id] === card,
                  "wheel reaches the focused minute on a 150% scrolling sheet")
        try key(card, 36, "\r", [.command])
        try check(try app.file.read().note(id)?.schedule.reminder == fire && !windows.reminderPanel.isVisible,
                  "paper saves the new reminder without firing early")
        while !windows.reminderPanel.isVisible && Date() < fire.addingTimeInterval(3) {
            try await Task.sleep(for: .milliseconds(60))
        }
        try check(windows.reminderPanel.isVisible && Date() >= fire && app.board.remindersDue(at: Date()).map(\.id) == [id],
                  "wheel-adjusted alarm appears at its new time")
        try await snap(windows.reminderPanel, "wheel-alarm", 100)
        app.acknowledge(id, fire: fire)
        app.paperSize.testVisibleHeight = nil
        app.paperSize.set(0.8)
        try await Task.sleep(for: .milliseconds(450))
        try await click(card, 288 * 0.8, 26 * 0.8, 1)
        try await Task.sleep(for: .milliseconds(400))
        try check(card.frame.width == 279 && app.inlineEditor?.timing == true, "open at minimal paper scale")
        let date = try point(card, "提醒我", .day)
        try await click(card, date.x, card.frame.height - date.y, 1)
        try roll(card, date, 1)
        try check(app.inlineEditor?.schedule.reminder == cal.date(byAdding: .day, value: 1, to: fire),
                  "date adjustment at 80% scale")
        try await click(card, date.x, card.frame.height - date.y, 2)
        try check(card.childWindows?.contains(where: { $0.isVisible }) == true,
                  "double-click still presents the native calendar")
    }
}
#endif
