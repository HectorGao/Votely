#if DEBUG
import AppKit
import VotelyCore

/// Only the isolated Checks bundle runs this suite. Capture this board's
/// own views and their placement, never the desktop or another app.
@MainActor
final class PaperChecks {
    let app: Workspace
    let windows: WindowManager
    let folder: URL
    var report = ""

    init(app: Workspace, windows: WindowManager, folder: URL) {
        self.app = app
        self.windows = windows
        self.folder = folder
    }

    private func check(_ test: Bool, _ message: String) throws {
        guard test else { throw Smoke.Failure(description: message) }
        report += "OK  \(message)\n"
    }

    private func post(_ type: NSEvent.EventType, to card: Panel, at location: CGPoint) throws {
        guard let event = NSEvent.mouseEvent(with: type, location: card.convertPoint(fromScreen: location),
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: card.windowNumber,
            context: nil, eventNumber: 12, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)
        else { throw Smoke.Failure(description: "paper input") }
        NSApp.postEvent(event, atStart: false)
    }

    private func pause(_ ms: Int = 410) async throws {
        try await Task.sleep(for: .milliseconds(ms))
    }

    private func shake(_ card: Panel, offsets: [CGFloat], release: Bool = true, grabY: CGFloat = 26) async throws {
        let hand = CGPoint(x: card.frame.minX + 144, y: card.frame.maxY - grabY)
        try post(.leftMouseDown, to: card, at: hand)
        var path = ""
        for dx in offsets {
            try await pause(45)
            if !release { path += "\(card.top.x)\t\(card.top.y)\t0.045\n" }
            try post(.leftMouseDragged, to: card, at: CGPoint(x: hand.x + dx, y: hand.y))
        }
        if release {
            try await pause(20)
            try post(.leftMouseUp, to: card, at: CGPoint(x: hand.x + (offsets.last ?? 0), y: hand.y))
        } else {
            try path.write(to: folder.appendingPathComponent("shake.tsv"), atomically: true, encoding: .utf8)
        }
    }

    private func heights(of card: Panel, for interval: TimeInterval) async throws -> [Int] {
        let start = ProcessInfo.processInfo.systemUptime
        var samples = [Int(card.frame.height)]
        while ProcessInfo.processInfo.systemUptime - start < interval {
            try await pause(5)
            let value = Int(card.frame.height)
            if samples.last != value { samples.append(value) }
        }
        return samples
    }

    private struct Sample {
        let name: String
        let image: NSBitmapImageRep
    }

    private func trace(_ name: String, panels: [Panel]) async throws -> [CGRect] {
        let start = ProcessInfo.processInfo.systemUptime
        var samples: [Sample] = []
        var positions: [CGRect] = []
        var log = ""
        for index in 0...15 {
            let left = start + Double(index) / 30 - ProcessInfo.processInfo.systemUptime
            // The native date field can take longer to rasterize than a
            // sample period. Never starve the main run loop catching up.
            if index > 0 { try await Task.sleep(for: .seconds(max(0.005, left))) }
            let stamp = ProcessInfo.processInfo.systemUptime - start
            positions.append(panels[0].frame)
            for (page, panel) in panels.enumerated() where panel.isVisible {
                guard let view = panel.contentView else { continue }
                view.layoutSubtreeIfNeeded()
                panel.displayIfNeeded()
                guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: bitmap)
                let key = String(format: "%@-%02d-%d", name, index, page)
                let frame = panel.frame
                samples.append(Sample(name: key, image: bitmap))
                log += "\(key)\t\(stamp)\t\(frame.minX)\t\(frame.maxY)\t\(frame.width)\t\(frame.height)\t\(panel.alphaValue)\n"
            }
        }
        for sample in samples {
            try sample.image.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(sample.name + ".png"))
        }
        try log.write(to: folder.appendingPathComponent(name + ".tsv"), atomically: true, encoding: .utf8)
        return positions
    }

    func run(create: (String, Schedule?) throws -> UUID,
             snap: (NSWindow?, String, Int) async throws -> Void,
             click: (NSWindow, CGFloat, CGFloat, Int) async throws -> Void,
             key: (Panel, UInt16, String, NSEvent.ModifierFlags) throws -> Void,
             drag: (Panel, CGPoint, Bool) async throws -> Void) async throws {
        let now = Date()
        let english = AppLanguage.shared.current == .english
        let week = try create(english ? "Sort travel photos\nSend ten favorites to my family." : "整理旅行照片\n选出十张，寄给家人。",
                              Schedule(reminder: now.addingTimeInterval(604800)))
        let day = try create(english ? "Mail the postcards" : "寄出明信片", Schedule(deadline: now.addingTimeInterval(86400)))
        let soon = try create(english ? "Pick up coffee" : "出门取咖啡", Schedule(reminder: now.addingTimeInterval(600)))
        app.stack(day, onto: soon)
        app.stack(week, onto: day)
        app.tick(now)
        guard let card = windows.cards[week], let screen = NSScreen.main?.visibleFrame else {
            throw Smoke.Failure(description: "missing clock stack")
        }
        let top = CGPoint(x: round(screen.midX - DesktopCard.width / 2), y: round(screen.midY + 260))
        app.move(week, to: top)
        try await snap(card, "horizons", 540)
        let initial = card.frame
        let board = app.board
        report += "Starting point: \(card.top), requested: \(top)\n"
        try check(card.top == top && !windows.hub.isVisible, "a new move interrupts an unfinished merge at its new position")
        app.appearance = "dark"
        try await snap(card, "horizons-dark", 200)
        app.appearance = "light"
        try await pause(120)
        let clock = CGPoint(x: initial.minX + 288, y: initial.maxY - 26)
        try post(.leftMouseDown, to: card, at: clock)
        try post(.leftMouseUp, to: card, at: clock)
        let opening = try await trace("open", panels: [card])
        try await snap(card, "paper-clock", 80)
        try check(app.inlineEditor?.timing == true && app.inlineEditor?.draft.target == week &&
                  !windows.hub.isVisible && windows.cards[week] === card && card.turnPage == nil,
                  "clock opens on the clicked paper without a hub or wheel interception")
        report += "Opening heights: \(opening.map { Int($0.height) })\n"
        try check(card.frame.height > initial.height && card.frame.width == initial.width &&
                  opening.allSatisfy { abs($0.maxY - initial.maxY) < 1 }, "expansion keeps the top of the same window anchored")
        guard let editor = app.inlineEditor else { throw Smoke.Failure(description: "clock editor") }
        editor.setDeadline(now.addingTimeInterval(690000), allDay: false)
        card.resignKey()
        try await pause(100)
        try check(app.inlineEditor === editor && app.board == board, "focus loss alone never applies a half-set date")
        card.makeKeyAndOrderFront(nil)
        try await snap(card, "paper-both", 390)
        editor.setRepeat(.weekdays, now: now)
        editor.setDeadline(now.addingTimeInterval(690000), allDay: true)
        try await snap(card, "paper-date", 390)
        try key(card, 53, "\u{1b}", [])
        let closing = try await trace("close", panels: [card])
        report += "Closing heights: \(closing.map { Int($0.height) })\n"
        try check(app.inlineEditor == nil && app.board == board && card.frame == initial, "escape restores times, order and geometry")
        if !windows.reduceMotion {
            try check(Set(opening.map(\.height)).count >= 4 && Set(closing.map(\.height)).count >= 4,
                      "opening and folding pass through intermediate heights")
        }
        try await click(card, 288, card.frame.height - 23, 1)
        try await snap(card, "lower-clock", 250)
        try check(app.inlineEditor?.draft.target == soon && app.inlineEditor?.timing == true &&
                  windows.cards[soon] === card && !windows.hub.isVisible, "exposed strip targets that sheet in the same stack")
        try key(card, 53, "\u{1b}", [])
        try await pause()
        app.reveal(week, preview: false)
        try await pause()
        try await shake(card, offsets: [8, -6, 9, -8, 6, 0])
        try await pause(100)
        try check(windows.cards.count == 1 && app.draggingID == nil, "a small wobble leaves the stack alone")
        try await shake(card, offsets: [42, -43, 40, 0], release: false)
        try await pause(24)
        report += "Shake: cards=\(windows.cards.count), dragging=\(app.draggingID != nil), motion=\(windows.motion.active)\n"
        try check(windows.cards.count == 3 && app.draggingID == week, "shake separates the stack while held")
        try post(.leftMouseUp, to: card, at: CGPoint(x: card.frame.minX + 144, y: card.frame.maxY - 26))
        guard let second = windows.cards[day], let third = windows.cards[soon] else {
            throw Smoke.Failure(description: "missing loose sheets")
        }
        let travel = try await trace("spread", panels: [second, third, card])
        report += "Travel: \(travel.map { Int($0.minX) })\n"
        try check(app.draggingID == nil && !windows.motion.active && windows.cards.count == 3,
                  "mouse up releases the paper without immediate re-merging")
        let frames = [card.frame, second.frame, third.frame]
        try check(frames.allSatisfy { screen.contains($0) } && !frames[0].intersects(frames[1]) &&
                  !frames[2].intersects(frames[0]) && !frames[2].intersects(frames[1]), "three real windows have room for all titles")
        if !windows.reduceMotion { try check(Set(travel.map(\.origin.x)).count >= 4, "sheets travel across frames") }
        try await snap(card, "loose", 60)
        let back = CGPoint(x: card.frame.minX + 68, y: card.frame.minY + 29)
        try post(.leftMouseDown, to: card, at: back)
        try post(.leftMouseUp, to: card, at: back)
        _ = try await trace("return", panels: [second, third, card])
        try check(app.board == board && windows.cards.count == 1 && !second.isVisible && !third.isVisible,
                  "one click gathers in order with no stray windows or changed reminders")
        try check(app.spread(week), "spread also available without shaking")
        try await pause(490)
        guard let hand = windows.cards[day], let last = windows.cards[soon] else { throw Smoke.Failure(description: "second spread") }
        let anchor = hand.top
        try await shake(hand, offsets: [43, -44, 40, 0])
        _ = try await trace("gather", panels: [hand, last, card])
        try check(windows.cards.count == 1 && card.top == anchor && app.draggingID == nil &&
                  app.board.members(of: app.board.note(week)!).map(\.id) == [week, day, soon],
                  "reshaking a loose sheet gathers its original siblings at the hand")
        app.move(week, to: top)
        try check(app.spread(week), "spread for manual reorder")
        try await pause(460)
        guard let moving = windows.cards[soon], let target = windows.cards[day] else { throw Smoke.Failure(description: "missing drag source") }
        try await drag(moving, CGPoint(x: target.frame.midX, y: target.frame.midY), true)
        try await pause(400)
        try await drag(card, CGPoint(x: moving.frame.midX, y: moving.frame.midY), true)
        try await pause(420)
        try check(app.board.members(of: app.board.note(week)!).map(\.id) == [week, soon, day] &&
                  windows.cards.count == 1, "two deliberate drops set a new order")
        try check(try app.file.read() == app.board, "reordered paper survives a disk round trip")

        // Observe the actual panel geometry with no rendering or file work
        // in the loop. Caching native date controls can itself cost frames.
        app.move(week, to: top)
        try await pause(110)
        let collapsed = card.frame
        let bodyClock = CGPoint(x: card.frame.minX + 110, y: card.frame.maxY - 136)
        try post(.leftMouseDown, to: card, at: bodyClock)
        try post(.leftMouseUp, to: card, at: bodyClock)
        let liveHeights = try await heights(of: card, for: 0.52)
        report += "Live clock, distinct heights: \(liveHeights)\n"
        try check(app.inlineEditor?.timing == true && !windows.hub.isVisible, "primary time row opens on paper too")
        if !windows.reduceMotion {
            try check(liveHeights.count >= 6 && liveHeights == liveHeights.sorted(), "clock expands monotonically at display cadence")
        }
        let old = app.board.note(week)
        let changedAt = Date()
        try await click(card, 54, card.frame.height - 211, 1)
        let chosen = app.inlineEditor?.schedule.reminder
        try check(abs((chosen?.timeIntervalSince(changedAt) ?? 0) - 600) < 2 &&
                  app.board.note(week) == old, "ten-minute button only changes the time draft")
        try await click(card, 304, card.frame.height - 130, 1)
        try await pause(160)
        try check(app.inlineEditor == nil && app.board.note(week)?.schedule.reminder == chosen &&
                  app.board.note(week)?.text == old?.text && app.board.note(week)?.position == old?.position,
                  "save button only changes the schedule")
        app.tick(chosen!.addingTimeInterval(-35))
        try await snap(card, "seconds", 330)
        try check(app.needsSeconds && !windows.reminderPanel.isVisible, "live seconds in the final minute")
        app.tick(chosen!)
        try await snap(card, "arrived", 370)
        try check(windows.reminderPanel.isVisible, "edited time actually produces an alert")
        app.acknowledge(week, fire: chosen!)
        app.tick(Date())
        try await pause()
        try check(!windows.reminderPanel.isVisible, "acknowledging removes the alert")
        app.compose(week)
        let pending = "还没保存的新文字"
        app.editor.type(pending)
        app.hide()
        app.editInPlace(week, timing: true)
        guard let clockEditor = app.inlineEditor else { throw Smoke.Failure(description: "timing alongside text draft") }
        clockEditor.setReminder(now.addingTimeInterval(-50))
        try key(card, 36, "\r", .command)
        try check(app.inlineEditor === clockEditor && clockEditor.issue != nil && app.board.note(week)?.schedule.reminder == chosen,
                  "invalid time is not saved")
        clockEditor.setReminder(now.addingTimeInterval(9000))
        clockEditor.setRepeat(.daily, now: now)
        clockEditor.setDeadline(now.addingTimeInterval(12000), allDay: false)
        try key(card, 36, "\r", .command)
        let revised = try app.file.read()
        let revisedTime = revised.note(week)?.schedule
        try check(revisedTime?.repetition == .daily && revisedTime?.deadline != nil &&
                  revised.drafts[week.uuidString]?.text == pending &&
                  revised.drafts[week.uuidString]?.customSchedule == revisedTime &&
                  revised.note(week)?.text == old?.text && revised == app.board, "cmd-return persists both dates and preserves the other text draft")
        try await pause(450)
        try await click(card, 288, 26, 1)
        try await pause(220)
        report += "Before clear: frame=\(card.frame), key=\(card.isKeyWindow), timing=\(app.inlineEditor?.timing == true), board matches=\(app.board.note(week)?.schedule == revisedTime)\n"
        try await snap(card, "before-clear", 0)
        try await click(card, 52, card.frame.height - 130, 1)
        try await pause(260)
        report += "After clear: frame=\(card.frame), key=\(card.isKeyWindow), timing=\(app.inlineEditor?.timing == true), board matches=\(app.board.note(week)?.schedule == revisedTime)\n"
        try await snap(card, "after-clear", 0)
        try check(app.inlineEditor != nil && app.inlineEditor?.schedule.anchor == nil && app.board.note(week)?.schedule == revisedTime,
                  "clear times is reversible until save")
        try await click(card, 235, card.frame.height - 130, 1)
        try await pause(240)
        try check(app.inlineEditor == nil && app.board.note(week)?.schedule == revisedTime, "cancel button restores both times")
        app.compose(week)
        app.discard()
        app.tick(Date())

        for viewport in NSScreen.screens.map(\.visibleFrame) {
            let edge = CGPoint(x: viewport.maxX - 5, y: viewport.minY + 6)
            app.move(week, to: edge)
            try await pause(180)
            let before = card.frame
            app.editInPlace(week, timing: true)
            try await pause(450)
            try check(viewport.contains(card.frame) && card.frame.minY == viewport.minY &&
                      app.board.note(week)?.position == edge, "expanded panel stays on its own display at \(viewport.origin)")
            try key(card, 53, "\u{1b}", [])
            try await pause()
            try check(card.frame == before && app.board.note(week)?.position == edge, "close returns to original visible edge")
        }

        app.move(week, to: top)
        for delay in [75, 25, 125, 185, 85] {
            app.editInPlace(week, timing: true)
            try await pause(delay)
            try key(card, 53, "\u{1b}", [])
            try await pause(60)
            app.editInPlace(week, timing: true)
            try await pause(410)
            report += "Reopen: delay=\(delay), clock=\(app.inlineEditor?.timing == true), frame=\(card.frame), anchor=\(top), collapsed=\(collapsed.height), same=\(card === windows.cards[week]), editable=\(card.editable)\n"
            let passed = app.inlineEditor?.timing == true && card.frame.height > collapsed.height && card.top == top
            if !passed { try await snap(card, "reopen-issue", 0) }
            try check(passed, "rapid open-close-open after \(delay) ms retargets the same card")
            try key(card, 53, "\u{1b}", [])
            try await pause()
        }
        try await shake(card, offsets: [46, -45, 45, 0], grabY: 68)
        try await pause(95)
        try check(windows.cards.count == 3 && app.inlineEditor == nil, "shake from the title also works")
        let originalPanels = Array(windows.cards.values)
        app.gather(week)
        try await pause(55)
        try check(app.spread(week), "reverse a gather before it finishes")
        try await pause(50)
        app.setDesktopHidden(true)
        app.setDesktopHidden(false)
        try await pause(540)
        try check(windows.cards.count == 3 && windows.cards.values.allSatisfy { $0.isVisible && $0.alphaValue == 1 && !$0.inTransit } &&
                  originalPanels.allSatisfy { !$0.isVisible } && !windows.motion.active,
                  "rapid gather, spread and visibility reversal retires every old panel")

        if !windows.reduceMotion {
            let source = windows.cards[week]!.frame
            app.setDesktopHidden(true)
            try await pause(110)
            guard let plane = windows.flights[week] else { throw Smoke.Failure(description: "no return animation") }
            let middle = plane.frame
            app.setDesktopHidden(false)
            let reversed = windows.flights[week]?.frame ?? .zero
            try check(plane === windows.flights[week], "reversing desktop hide reuses the same traveling paper")
            try await pause(80)
            let returning = plane.frame
            report += "Menu widths: \(source.width) -> \(middle.width) -> \(reversed.width) -> \(returning.width)\n"
            try check(middle.width > 14 && middle.width < source.width &&
                      abs(reversed.width - middle.width) < 24 && returning.width >= middle.width,
                      "menu-bar flight reverses from its current position")
            try await pause(320)
            try check(windows.flights.isEmpty && !plane.isVisible && windows.cards[week]?.frame == source,
                      "reversal lands exactly at the initial position")
        }
        app.testReducedMotion = true
        app.gather(week)
        try await pause(120)
        try check(!windows.motion.active && windows.cards.count == 1, "reduce motion gathers without traveling")
        try check(app.spread(week) && !windows.motion.active, "reduce motion spreads without traveling")
        app.gather(week)
        try await pause(140)
        guard let quiet = windows.cards[week] else { throw Smoke.Failure(description: "quiet card") }
        let short = quiet.frame.height
        app.editInPlace(week, timing: true)
        let quietHeights = try await heights(of: quiet, for: 0.32)
        try check(quietHeights.count <= 2 && quiet.frame.height > short, "reduce motion opens clock in a single step")
        try key(quiet, 53, "\u{1b}", [])
        try await pause(220)
        try check(quiet.frame.height == short && windows.cards.count == 1, "reduced-motion close preserves stack")
        app.testReducedMotion = false
        try check(app.spread(week), "spread before completing a moving sheet")
        guard let caught = windows.cards[day] else { throw Smoke.Failure(description: "sheet in transit") }
        try await pause(60)
        app.complete(day)
        try await pause(460)
        try check(!caught.isVisible && windows.cards.count == 2 && app.board.note(day)?.isCompleted == true,
                  "completing a sheet during flight leaves no ghost panel")
        try await sizeChecks(front: week, next: soon, create: create, snap: snap, click: click, key: key)
        try check(try app.file.read() == app.board, "all test changes persisted")
    }

    private func sizeChecks(front: UUID, next: UUID, create: (String, Schedule?) throws -> UUID,
                            snap: (NSWindow?, String, Int) async throws -> Void,
                            click: (NSWindow, CGFloat, CGFloat, Int) async throws -> Void,
                            key: (Panel, UInt16, String, NSEvent.ModifierFlags) throws -> Void) async throws {
        app.gather(front)
        let independent = try create(AppLanguage.shared.current == .english ? "Visit the gallery" : "下午去看展览", nil)
        app.toggleFloat(independent)
        try await pause(470)
        guard let source = windows.cards[front], let pinned = windows.cards[independent] else {
            throw Smoke.Failure(description: "stack and pinned card")
        }
        let original = source.frame, anchor = source.top, neighbor = pinned.frame, board = app.board
        let hand = CGPoint(x: original.maxX - 16, y: original.minY + 10)
        let end = CGPoint(x: hand.x + original.width * 0.20, y: hand.y - original.height * 0.20)
        try post(.leftMouseDown, to: source, at: hand)
        try await pause(65)
        try post(.leftMouseDragged, to: source, at: end)
        try await snap(source, "scaling", 240)
        report += "Corner: \(original) -> \(source.frame), other \(neighbor) -> \(pinned.frame), \(app.paperSize.percent)%\n"
        try check(app.paperSize.resizingID == front && app.paperSize.percent == 120 && !app.canRestartForUpdate &&
                  source.frame.width == 418 && pinned.frame.width == 418 && source.top == anchor,
                  "one corner drag scales the entire desktop including the pinned card")
        try post(.leftMouseUp, to: source, at: end)
        try await snap(source, "scaled", 200)
        try check(app.paperSize.resizingID == nil && app.board == board && app.draggingID == nil &&
                  app.paperSize.percent == 120 && pinned.top.x == neighbor.minX,
                  "scale is independent from note positions, reminders and grouping")
        try await click(source, 288 * 1.2, 26 * 1.2, 1)
        try await snap(source, "scaled-clock", 260)
        try check(app.inlineEditor?.timing == true && !windows.hub.isVisible && source.frame.width == 418 &&
                  source.frame.height > original.height * 1.2, "a scaled clock can be clicked and expands in place")
        let time = Date()
        try await click(source, 52 * 1.2, source.frame.height - 161 * 1.2, 1)
        try check(abs((app.inlineEditor?.schedule.reminder?.timeIntervalSince(time) ?? 0) - 600) < 2,
                  "the scaled ten-minute preset receives the click in the displayed position")
        try key(source, 53, "\u{1b}", [])
        try await pause(380)
        try await click(source, 82 * 1.2, 69 * 1.2, 2)
        try await snap(source, "scaled-text", 180)
        try check(app.inlineEditor?.draft.target == front && app.inlineEditor?.timing == false,
                  "scaled body still receives the double-click")
        try key(source, 53, "\u{1b}", [])
        try await pause(370)
        try await click(source, 100 * 1.2, source.frame.height - 25 * 1.2, 1)
        try check(windows.cards[next] === source && source.frame.width == 418, "a scaled preview opens in the same window")
        app.reveal(front, preview: false)
        try await pause(400)
        try check(app.spread(front), "spread at 120%")
        try await pause(470)
        try check(windows.cards[next]?.frame.intersects(source.frame) == false &&
                  windows.cards.values.allSatisfy { $0.frame.width == 418 },
                  "newly separated sheets use the same scale and do not overlap")
        app.setDesktopHidden(true)
        try await pause(390)
        app.setDesktopHidden(false)
        try await pause(450)
        guard let sheet = windows.cards[next] else { throw Smoke.Failure(description: "scaled sheet missing") }
        try check(windows.cards.values.allSatisfy { $0.frame.width == 418 }, "hide and return keep the chosen size")
        windows.showSettings(.general)
        try await snap(windows.settingsWindow, "settings-size", 230)
        if let settings = windows.settingsWindow {
            try await click(settings, 579, 135, 1)
            try await pause(170)
            try check(app.paperSize.scale == 1 && sheet.frame.width == 348, "the settings reset button resizes real panels")
            try await click(settings, 444, 135, 1)
            try check(app.paperSize.percent > 120 && sheet.frame.width > 418, "the settings slider sets a shared scale")
        }
        windows.settingsWindow?.orderOut(nil)
        try await click(sheet, sheet.frame.width - 10, sheet.frame.height - 10, 2)
        try await pause(210)
        try check(app.paperSize.scale == 1 && windows.cards.values.allSatisfy { $0.frame.width == 348 },
                  "double-click any corner to restore every paper")
        app.paperSize.set(0.8)
        try await pause(200)
        try check(windows.cards.values.allSatisfy { $0.frame.width == 279 }, "the smallest size has matching native frames")
        app.paperSize.reset(reduceMotion: true)
        try check(app.paperSize.scale == 1, "reduced motion restores size immediately")
        try await pause(130)
        app.gather(front)
        app.paperSize.testVisibleHeight = 680
        app.paperSize.set(1.50)
        try await pause(450)
        guard let large = windows.cards[front] else { throw Smoke.Failure(description: "large card") }
        try await click(large, 288 * 1.50, 26 * 1.50, 1)
        try await snap(large, "small-display", 360)
        try check(app.inlineEditor?.timing == true && large.frame.width == 522 && large.frame.height <= 680,
                  "150% on a short display keeps the action row on screen")
        app.paperSize.testVisibleHeight = 560
        try await snap(large, "scrolling-form", 430)
        try check(large.frame.height <= 560 && large.turnPage == nil,
                  "very short displays route the wheel to the form instead of turning a page")
        try await click(large, 234 * 1.5, large.frame.height - 80 * 1.5, 1)
        try check(app.inlineEditor == nil, "short-screen clock cancel remains clickable at 150%")
        app.paperSize.testVisibleHeight = nil
        app.paperSize.reset(reduceMotion: true)
        try await pause(360)
        try check(app.spread(front), "spread after using the maximum scale")
        try await pause(470)
        app.toggleFloat(independent)
        if Bundle.main.bundleIdentifier == "io.github.HectorGao.Votely.Checks" {
            let pref = PaperSizing(defaults: .standard)
            pref.set(1.27)
            let reopened = PaperSizing(defaults: .standard)
            try check(reopened.percent == 127, "a new sizing model reads the shared preference")
            reopened.reset(reduceMotion: true)
            try check(PaperSizing(defaults: .standard).percent == 100, "reset persists in the isolated test bundle")
        }
        try await pickupChecks(front: front, second: independent, last: next, snap: snap)
    }

    private func pickupChecks(front: UUID, second: UUID, last: UUID,
                              snap: (NSWindow?, String, Int) async throws -> Void) async throws {
        guard let screen = NSScreen.main?.visibleFrame, let hand = windows.cards[front],
              let middle = windows.cards[second], let destination = windows.cards[last] else {
            throw Smoke.Failure(description: "pickup windows")
        }
        let x = round(screen.midX - 174), y = round(screen.midY + 200)
        app.move(front, to: CGPoint(x: x, y: y))
        app.move(second, to: CGPoint(x: x - 380, y: y))
        app.move(last, to: CGPoint(x: x + 380, y: y))
        try await pause(300)
        let home = hand.top, origin = CGPoint(x: home.x + 143, y: home.y - 26)
        let a = CGPoint(x: middle.frame.midX, y: middle.frame.midY)
        let b = CGPoint(x: destination.frame.midX, y: destination.frame.midY)
        let end = destination.top
        let board = app.board
        try post(.leftMouseDown, to: hand, at: origin)
        try await pause(160)
        try check(app.pickup == nil && hand.top == home, "a short click doesn't activate pickup")
        try await snap(hand, "pickup-ready", 500)
        try check(app.pickup?.source == front && app.draggingID == front &&
                  (app.reduceMotion || hand.top.y == home.y + 5), "holding the grip lifts the paper")
        try post(.leftMouseUp, to: hand, at: origin)
        try await pause(380)
        try check(app.pickup == nil && app.draggingID == nil && app.board == board && hand.top == home,
                  "releasing a stationary long press leaves the paper undisturbed")
        try post(.leftMouseDown, to: hand, at: origin)
        try await pause(580)
        try post(.leftMouseDragged, to: hand, at: a)
        try await snap(hand, "pickup-over", 250)
        try check(app.stackTarget == second && app.pickup?.collected.isEmpty == true &&
                  app.pickupPages(for: front).map(\.id) == [second], "instant preview in long-press mode")
        try await snap(hand, "pickup-first", 390)
        try check(app.pickup?.collected == [second] && windows.cards.count == 3 && app.board == board,
                  "a deliberate pause collects the next paper without changing the board")
        try post(.leftMouseDragged, to: hand, at: b)
        try await snap(hand, "pickup-two", 640)
        try check(app.pickup?.collected == [second, last] && (try app.file.read()) == board,
                  "two staged targets are in hand order and the disk still has three notes")
        let back = CGPoint(x: origin.x + 50, y: origin.y - 65)
        try post(.leftMouseDragged, to: hand, at: back)
        try await snap(hand, "pickup-cancel", 380)
        try check(app.pickup?.returning == true, "the original paper is a large cancel target")
        try post(.leftMouseUp, to: hand, at: back)
        try await pause(350)
        try check(app.board == board && hand.top == home && windows.cards.count == 3 && app.pickup == nil,
                  "cancel restores all three positions and the original data")
        let body = CGPoint(x: home.x + 110, y: home.y - 69)
        try post(.leftMouseDown, to: hand, at: body)
        try await pause(570)
        try post(.leftMouseDragged, to: hand, at: a)
        try await pause(500)
        try post(.leftMouseDragged, to: hand, at: b)
        try await pause(105)
        try post(.leftMouseUp, to: hand, at: b)
        try await snap(hand, "pickup-finished", 540)
        try check(windows.cards.count == 1 && windows.cards[front] === hand && app.pickup == nil &&
                  app.draggingID == nil && app.stackTarget == nil && hand.top == end &&
                  app.board.members(of: app.board.note(front)!).map(\.id) == [front, second, last],
                  "a body hold, a pause and a quick final drop form one stack in order")
    }
}
#endif
