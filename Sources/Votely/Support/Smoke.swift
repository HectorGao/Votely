#if DEBUG
import AppKit
import AVFoundation
import Foundation
import VotelyCore
import UserNotifications

/// Runs only in the separate checks bundle. It never edits the real board,
/// schedules a notification, or opens an audio device.
@MainActor enum Smoke {
    struct Failure: Error { let description: String }

    static func run(_ app: Workspace, windows: WindowManager, folder: URL) async {
        let path = folder.appendingPathComponent("result.txt")
        var log = ""
        var locked: Bool {
            (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true
        }
        func check(_ test: Bool, _ label: String) throws {
            if !test { throw Failure(description: label) }
            log += "OK  " + label + "\n"
        }
        func snap(_ panel: NSWindow?, _ name: String, delay: Int = 155) async throws {
            try await Task.sleep(for: .milliseconds(delay))
            guard let panel, panel.isVisible, let content = panel.contentView else {
                throw Failure(description: "No window: " + name)
            }
            content.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
            let size = content.bounds
            try check(size.width >= 300 && size.width < (panel is GuideWindow ? 820 : 660) && size.height > 100 && size.height < 750,
                      "\(name): \(size.width) × \(size.height) pt")
            guard let image = content.bitmapImageRepForCachingDisplay(in: size) else {
                throw Failure(description: "No bitmap: " + name)
            }
            content.cacheDisplay(in: size, to: image)
            try image.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name+".png"))
        }
        func create(_ text: String, _ time: Schedule? = nil) throws -> UUID {
            app.compose()
            app.editor.type(text)
            app.editor.draft.customSchedule = time
            let count = app.board.notes.count
            app.save(app.editor)
            guard let first = app.board.notes.first, app.board.notes.count == count+1 else {
                throw Failure(description: "Save: " + text)
            }
            return first.id
        }
        func click(_ window: NSWindow, x: CGFloat, top: CGFloat, count: Int = 1) async throws {
            let location = CGPoint(x: x, y: window.frame.height - top)
            for press in 1...count {
            for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(with: kind, location: location,
                    modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: press, pressure: kind == .leftMouseDown ? 1 : 0) else {
                    throw Failure(description: "cannot create test click")
                }
                NSApp.postEvent(event, atStart: false)
            }
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        func key(_ panel: Panel, code: UInt16, text: String, flags: NSEvent.ModifierFlags = []) throws {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)
            else { throw Failure(description: "cannot create test key") }
            panel.sendEvent(event)
        }
        func wheel(_ panel: NSWindow, _ amount: Int32, withCommand: Bool = false) throws {
            guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1,
                                   wheel1: amount, wheel2: 0, wheel3: 0) else {
                throw Failure(description: "cannot create wheel input")
            }
            cg.flags = withCommand ? .maskCommand : []
            guard let event = NSEvent(cgEvent: cg) else { throw Failure(description: "scroll conversion") }
            // Only dispatch to the isolated test window, never to other apps.
            panel.sendEvent(event)
        }
        // Optional frame sequence of the sample window only. Keep file
        // encoding off the animation's critical path.
        func turn(_ panel: Panel, _ amount: Int32, _ label: String) async throws {
            try wheel(panel, amount)
            guard ProcessInfo.processInfo.environment["VOTELY_CHECK_MODE"] == "--check-stack",
                  let view = panel.contentView else { return }
            let start = ProcessInfo.processInfo.systemUptime
            var frames: [NSBitmapImageRep] = []
            for index in 0...12 {
                let delay = start + Double(index) / 30 - ProcessInfo.processInfo.systemUptime
                if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
                view.layoutSubtreeIfNeeded()
                panel.displayIfNeeded()
                guard let frame = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
                    throw Failure(description: "missing page turn frame")
                }
                view.cacheDisplay(in: view.bounds, to: frame)
                frames.append(frame)
            }
            for (index, frame) in frames.enumerated() {
                let file = folder.appendingPathComponent(String(format: "\(label)-%02d.png", index))
                try frame.representation(using: .png, properties: [:])?.write(to: file)
            }
        }
        func drag(_ source: Panel, to target: CGPoint, dwell: Bool) async throws {
            try await Task.sleep(for: .milliseconds(120))
            source.contentView?.layoutSubtreeIfNeeded()
            func post(_ kind: NSEvent.EventType, _ point: CGPoint) {
                let event = NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: source.windowNumber,
                    context: nil, eventNumber: 2, clickCount: 1, pressure: kind == .leftMouseUp ? 0 : 1)!
                NSApp.postEvent(event, atStart: false)
            }
            post(.leftMouseDown, CGPoint(x: 158, y: source.frame.height - 26))
            post(.leftMouseDragged, source.convertPoint(fromScreen: target))
            try await Task.sleep(for: .milliseconds(dwell ? 620 : 110))
            log += "Drag: target=\(target), source=\(source.frame), tracked=\(app.draggingID != nil), hovering=\(app.stackTarget != nil)\n"
            try check((app.stackTarget != nil) == dwell, dwell ? "dwell previews merge" : "short overlap stays separate")
            post(.leftMouseUp, source.convertPoint(fromScreen: target))
            try await Task.sleep(for: .milliseconds(140))
        }

        func checkControls() async throws {
            let now = Date()
            let first = try create("准备设计评审\n核对演示顺序，带上转接头。", Schedule(deadline: now.addingTimeInterval(2700)))
            let second = try create("核对合同\n请小林确认交付日期。", Schedule(deadline: now.addingTimeInterval(6 * 3600)))
            let third = try create("给花浇水", Schedule(reminder: now.addingTimeInterval(2 * 86400)))
            let fourth = try create("交稿", Schedule(deadline: now.addingTimeInterval(-60)))
            app.stack(second, onto: third)
            app.stack(first, onto: second)
            app.tick(now)
            guard let card = windows.cards[first], let another = windows.cards[fourth] else {
                throw Failure(description: "expected one stack and one other card")
            }
            try check(card.level == .floating && another.level == .floating, "all visible panels float by default")
            try await snap(card, "timed-stack", delay: 460)
            try await snap(another, "due")
            app.appearance = "dark"
            try await snap(card, "timed-stack-dark")
            app.appearance = "light"
            app.showList()
            try await snap(windows.hub, "controls")
            let before = app.board
            // Use the row's pin rather than its title, including while hidden.
            windows.peek(fourth)
            try await click(windows.hub, x: 327, top: 158)
            let mixed = try app.file.read()
            try check(app.hasPinExceptions && mixed.pinExceptions == 1 && windows.hub.isVisible &&
                      another.level == WindowManager.desktop && card.level == .floating,
                      "overview unpins one card immediately, including during a temporary reveal")
            try await snap(windows.hub, "pins-mixed")
            try await snap(another, "unpin-one")
            try await click(windows.hub, x: 230, top: 73)
            try check(app.alwaysOnTop && app.board == before && another.level == .floating,
                      "a mixed global button restores all pinned notes")
            try await click(windows.hub, x: 78, top: 73)
            try check(app.desktopHidden && windows.cards.isEmpty && app.board == before, "menu bar hides without archiving")
            try await snap(windows.hub, "hidden")
            try await click(windows.hub, x: 327, top: 158)
            try check(app.hasPinExceptions && app.desktopHidden && windows.cards.isEmpty,
                      "a hidden desktop stays hidden when toggling a row")
            try await click(windows.hub, x: 327, top: 158)
            try check(app.board == before && windows.hub.isVisible, "the same overview pin returns to default")
            try await click(windows.hub, x: 78, top: 73)
            try await Task.sleep(for: .milliseconds(220))
            try check(!app.desktopHidden && windows.cards.count == 2 && windows.cards.values.allSatisfy { $0.alphaValue == 1 } &&
                      app.board == before, "menu bar restores placement, opacity and reading order")
            try await click(windows.hub, x: 230, top: 73)
            try check(!app.alwaysOnTop && windows.cards.values.allSatisfy { $0.level == WindowManager.desktop },
                      "menu turns global pinning off")
            try await snap(windows.hub, "pins-off")
            try await snap(windows.cards[first], "stack-pin-off")
            try await click(windows.hub, x: 230, top: 73)
            try check(app.alwaysOnTop && windows.cards.values.allSatisfy { $0.level == .floating },
                      "menu turns global pins back on for cards already on screen")
            try await snap(windows.cards[first], "stack-pin-on")
            try await click(windows.hub, x: 230, top: 73)
            app.toggleFloat(fourth)
            app.alwaysOnTop = true
            app.alwaysOnTop = false
            try check(windows.cards[fourth]?.level == .floating && windows.cards[first]?.level == WindowManager.desktop,
                      "manual pin remains independent of global setting")
            app.alwaysOnTop = true
            windows.closeHub()
            guard let pinned = windows.cards[first] else { throw Failure(description: "missing pinned card") }
            let order = app.board.active.map(\.id)
            try await click(pinned, x: 320, top: 26)
            try check(app.hasPinExceptions && windows.cards.count == 3 &&
                      windows.cards[first]?.level == WindowManager.desktop &&
                      windows.cards[second]?.level == .floating && windows.cards[fourth]?.level == .floating,
                      "desktop pin removes only the first page from the global level")
            try await snap(windows.cards[first], "unpin-stack")
            try await click(pinned, x: 320, top: 26)
            try check(windows.cards.count == 2 && windows.cards[first]?.level == .floating &&
                      app.board.active.map(\.id) == order && !app.hasPinExceptions,
                      "repinning the page rejoins the original stack and reading order")
            try await snap(windows.cards[first], "stack-pin-restored")
            app.showList()
            try await Task.sleep(for: .milliseconds(180))
            app.updateService = UpdateService(workspace: app)
            try await click(windows.hub, x: 350, top: 73)
            try check(windows.settingsWindow?.isVisible == true && !windows.hub.isVisible, "menu opens a dedicated settings window")
            try await snap(windows.settingsWindow, "settings")
            windows.showSettings(.reminders)
            try await snap(windows.settingsWindow, "settings-time")
            let prior = app.board
            guard let settings = windows.settingsWindow else { throw Failure(description: "missing settings window") }
            try await click(settings, x: 246, top: 168)
            try check(app.waitingForPreview && !windows.reminderPanel.isVisible, "test reminder waits three seconds")
            try await Task.sleep(for: .milliseconds(3100))
            try check(app.reminderPreview != nil && windows.reminderPanel.isVisible, "settings shows a standalone test reminder")
            try await snap(windows.reminderPanel, "preview")
            try await click(windows.reminderPanel, x: 305, top: windows.reminderPanel.frame.height - 30)
            try check(!windows.reminderPanel.isVisible && app.reminderPreview == nil && app.board == prior,
                      "test reminder never alters the board")
            app.appearance = "dark"
            try await snap(windows.settingsWindow, "settings-time-dark")
            app.appearance = "light"
            windows.showSettings(.shortcuts)
            try await snap(windows.settingsWindow, "shortcuts")
            windows.showSettings(.updates)
            try await snap(windows.settingsWindow, "updates")
            windows.settingsWindow?.orderOut(nil)
            guard let live = windows.cards[first] else { throw Failure(description: "lost stack") }
            try await click(live, x: 86, top: 70)
            try check(app.inlineEditor == nil && !windows.hub.isVisible, "single click does not open a panel")
            try await click(live, x: 86, top: 70, count: 2)
            try check(app.inlineEditor?.draft.target == first && !windows.hub.isVisible && live.turnPage == nil,
                      "double click edits the card in place")
            try await snap(live, "inline")
            let old = app.board.note(first)
            guard let edit = app.inlineEditor else { throw Failure(description: "inline editor") }
            guard let input = live.firstResponder as? NSTextView else {
                throw Failure(description: "inline text field did not receive focus")
            }
            if locked { log += "SKIP  inline window key ownership while the macOS session is locked\n" }
            else { try check(live.isKeyWindow, "inline card holds keyboard focus") }
            input.selectAll(nil)
            input.setMarkedText("lin", selectedRange: NSRange(location: 3, length: 0), replacementRange: input.selectedRange())
            app.tick(now.addingTimeInterval(2), reconcile: true)
            try check(input.hasMarkedText() && app.inlineEditor === edit, "refresh preserves Chinese marked text")
            input.insertText("临时修改", replacementRange: input.markedRange())
            try await Task.sleep(for: .milliseconds(65))
            try check(edit.draft.text == "临时修改", "text input reaches the card editor")
            app.tick(now.addingTimeInterval(5), reconcile: true)
            try check(app.inlineEditor === edit && live === windows.cards[first], "clock refresh preserves the editor")
            try key(live, code: 53, text: "\u{1b}")
            try check(app.board.note(first) == old && app.inlineEditor == nil && app.board.drafts.isEmpty, "escape reverts inline changes")
            try await Task.sleep(for: .milliseconds(120))
            try await click(live, x: 256, top: 26)
            guard let active = app.inlineEditor else { throw Failure(description: "pencil opens inline") }
            active.type("修改后的评审安排\n明天再核对一遍。")
            try key(live, code: 36, text: "\r", flags: .command)
            let changed = app.board.note(first)
            try check(changed?.text == "修改后的评审安排\n明天再核对一遍。" && changed?.schedule == old?.schedule &&
                      changed?.group == old?.group && changed?.position == old?.position &&
                      app.inlineEditor == nil && !windows.hub.isVisible, "inline save keeps alarm, stack and position")
            try check(try app.file.read() == app.board, "inline save round trip")
            app.setDesktopHidden(true)
            app.setDesktopHidden(false)
            app.setDesktopHidden(true)
            app.setDesktopHidden(false)
            try await Task.sleep(for: .milliseconds(420))
            try check(windows.cards.count == 2 && windows.cards.values.allSatisfy { $0.alphaValue == 1 && $0.isVisible },
                      "rapid hide and restore leaves no invisible panels")
            let plain = try create("喝水")
            guard let panel = windows.cards[plain] else { throw Failure(description: "untimed card") }
            try await click(panel, x: 88, top: 67, count: 2)
            guard let writer = app.inlineEditor else { throw Failure(description: "double-click plain card") }
            writer.type("1分钟后提醒我喝水")
            try await snap(panel, "inline-minute")
            let savedAt = Date()
            try key(panel, code: 36, text: "\r", flags: .command)
            guard let water = app.board.note(plain), let fire = water.schedule.reminder else {
                throw Failure(description: "missing new reminder after editing on the desktop")
            }
            try check(water.text == "喝水" && abs(fire.timeIntervalSince(savedAt) - 60) < 1 && !app.canRestartForUpdate,
                      "inline reminder starts at save; imminent alarm blocks restart")
            app.previewReminderCard()
            app.tick(fire)
            try check(windows.reminderPanel.isVisible && !app.waitingForPreview &&
                      app.reminderPreview == nil, "real alarm takes priority over preview")
            try await snap(windows.reminderPanel, "before-snooze")
            try await click(windows.reminderPanel, x: windows.reminderPanel.frame.width - 116, top: windows.reminderPanel.frame.height - 30)
            let deferred = app.board.note(plain)?.schedule.reminder
            try check(!windows.reminderPanel.isVisible && abs((deferred?.timeIntervalSinceNow ?? 0) - 600) < 2,
                      "10 minute snooze replaces the displayed reminder")
            app.complete(plain)
            app.tick(now.addingTimeInterval(2 * 86400 + 2))
            try check(windows.reminderPanel.isVisible, "a buried reminder breaks through")
            app.reminderCards = false
            try check(!windows.reminderPanel.isVisible, "system-only option closes the in-app prompt")
            app.reminderCards = true
            try await click(windows.reminderPanel, x: 305, top: windows.reminderPanel.frame.height-30)
            try check(!windows.reminderPanel.isVisible && app.board.note(third)?.isCompleted == true,
                      "complete directly from reminder")
        }

        func checkRealMinute() async throws {
            let audio = folder.appendingPathComponent("minute.aiff")
            let speech: String
            if FileManager.default.fileExists(atPath: audio.path) {
                speech = try await VoiceSession.replay(audio)
                log += "Synthetic speech: \(speech)\n"
            } else {
                speech = "1分钟后提醒我喝水"
                log += "SKIP  Tingting voice unavailable; using a text transcript.\n"
            }
            app.compose()
            let start = Date()
            app.voice.onResult?(speech, true)
            guard let item = app.board.active.first, let fire = item.schedule.reminder else {
                throw Failure(description: "one-minute utterance did not produce a reminder")
            }
            try check(item.text == "喝水" && abs(fire.timeIntervalSince(start) - 60) < 1,
                      "1分钟后提醒我喝水 → one card and a real 60 second reminder")
            let other = try create("等待下一次会议")
            app.stack(other, onto: item.id)
            try await Task.sleep(for: .milliseconds(430))
            guard let page = windows.cards[other] else { throw Failure(description: "minute stack") }
            try await click(page, x: 288, top: 26)
            guard let local = app.inlineEditor, local.timing else { throw Failure(description: "minute clock") }
            let earlier = Date().addingTimeInterval(5)
            local.setReminder(earlier)
            try key(page, code: 36, text: "\r", flags: .command)
            let initial = app.now
            try await Task.sleep(for: .seconds(2.4))
            try check(app.now > initial && app.now < earlier && app.needsSeconds && !windows.reminderPanel.isVisible,
                      "last-minute seconds run on a real clock before the first alarm")
            while !windows.reminderPanel.isVisible && Date() < earlier.addingTimeInterval(2) {
                try await Task.sleep(for: .milliseconds(50))
            }
            try check(windows.reminderPanel.isVisible && Date() >= earlier &&
                      app.board.remindersDue(at: Date()).map(\.id) == [other], "alarm saved on the sheet fires independently")
            app.acknowledge(other, fire: earlier)
            app.setFocus(other)
            app.setDesktopHidden(true)
            try check(windows.cards.isEmpty && !windows.reminderPanel.isVisible, "no early reminder while hidden")
            while !windows.reminderPanel.isVisible && Date() < fire.addingTimeInterval(4) {
                try await Task.sleep(for: .milliseconds(80))
            }
            let elapsed = Date().timeIntervalSince(start)
            try check(windows.reminderPanel.isVisible && Date() >= fire && elapsed < 63,
                      "real timer opened a non-activating reminder after \(String(format: "%.2f", elapsed)) seconds")
            try check(windows.cards.isEmpty && app.desktopHidden && app.focusID == other, "reminder respects hidden focus")
            try await snap(windows.reminderPanel, "minute")
            try await click(windows.reminderPanel, x: 53, top: windows.reminderPanel.frame.height - 30)
            try check(!windows.reminderPanel.isVisible && app.board.note(item.id)?.active == true,
                      "acknowledge hides the alert and keeps the task")
            let saved = try app.file.read()
            try check(saved.remindersDue(at: Date()).isEmpty, "dismissal persisted for this occurrence")

            // Exercise an inferred clock against real wall time, with the
            // desktop still hidden and no timer or notification mocks.
            let calendar = Calendar.current
            let target = calendar.dateInterval(of: .minute, for: Date().addingTimeInterval(68))!.start
            let due = target.addingTimeInterval(900)
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy年M月d日 HH:mm"
            let phrase = formatter.string(from: due) + " 要做ppt汇报"
            let typed = try create(phrase)
            try check(app.board.note(typed)?.schedule.reminder == target && app.board.note(typed)?.schedule.deadline == due &&
                      app.board.note(typed)?.text == "做ppt汇报" && !windows.reminderPanel.isVisible, "typed calendar task scheduled \(phrase)")
            while !windows.reminderPanel.isVisible && Date() < target.addingTimeInterval(4) {
                try await Task.sleep(for: .milliseconds(80))
            }
            try check(windows.reminderPanel.isVisible && Date() >= target &&
                      app.board.remindersDue(at: Date()).map(\.id) == [typed], "real typed reminder appeared \(Date().timeIntervalSince(target)) s after target")
            try await snap(windows.reminderPanel, "typed-alert")
            app.acknowledge(typed, fire: target)
            let final = try app.file.read()
            try check(!windows.reminderPanel.isVisible && final.note(typed)?.schedule.deadline == due &&
                      final.remindersDue(at: due).isEmpty, "dismiss keeps deadline without a second reminder")
        }

        func checkDesktop() async throws {
            let hotkeys = Shortcuts()
            let conflicts = hotkeys.register()
            hotkeys.unregister()
            log += conflicts.isEmpty ? "OK  both Carbon shortcuts registered\n" : "Occupied shortcuts: \(conflicts)\n"
            app.compose()
            try await snap(windows.hub, "capture")
            windows.hub.makeKeyAndOrderFront(nil)
            try await Task.sleep(for: .milliseconds(220))
            let responder = windows.hub.firstResponder
            if locked { log += "SKIP  menu panel key ownership while the macOS session is locked\n" }
            else { try check(windows.hub.isKeyWindow, "panel owns keyboard focus") }
            try check(responder is NSTextView, "editor receives keyboard focus on opening")
            try await click(windows.hub, x: 68, top: windows.hub.frame.height - 32)
            try check(app.editor.timing, "click clock button")
            app.editor.cancelTiming()
            app.editor.beginTiming()
            app.editor.type("校对时追加的文字")
            app.editor.cancelTiming()
            try check(app.editor.draft.text == "校对时追加的文字", "cancelling a time edit preserves typed text")
            try await Task.sleep(for: .milliseconds(100))
            app.editor.type("今天下午四点半提醒我，五点前把评审稿发给林老师")
            app.editor.draft.reference = Calendar.current.startOfDay(for: Date())
            try await snap(windows.hub, "detected")
            app.editor.beginTiming()
            try await snap(windows.hub, "clock")
            app.editor.cancelTiming()
            app.discard()
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
            let reference = Calendar.current.date(bySettingHour: 16, minute: 30, second: 0, of: tomorrow)!
            let due = reference.addingTimeInterval(1800)
            let first = try create("把评审稿发给林老师\n记得附上新版预算表。",
                                   Schedule(reminder: reference.addingTimeInterval(5), deadline: due))
            app.tick(reference.addingTimeInterval(7))
            let second = try create("给录音笔充电", Schedule(reminder: reference.addingTimeInterval(9000)))
            let third = try create("做一张城市声音地图\n从轮渡靠岸的声音开始。")
            let fourth = try create("核对采样计划", Schedule(deadline: reference.addingTimeInterval(120000)))
            try check(windows.cards.count == 4, "four distinct desktop windows")
            try check(app.alwaysOnTop && windows.cards.values.allSatisfy { $0.level == .floating }, "all cards float by default")
            app.alwaysOnTop = false
            try check(windows.cards.values.allSatisfy { $0.level == WindowManager.desktop }, "global off returns to desktop")
            try await snap(windows.cards[third], "idea")
            try await snap(windows.cards[first], "task")
            app.compose(first)
            let editorA = app.editor
            editorA.type("更新后的评审稿")
            app.compose(second)
            app.save(editorA)
            try check(app.board.note(second)?.text == "给录音笔充电", "rejected stale editor")
            app.compose(first)
            try check(app.editor.draft.text == "更新后的评审稿", "preserved the draft by UUID")
            app.discard()
            if let source = windows.cards[second], let target = windows.cards[third] {
                let position = source.frame
                let middle = CGPoint(x: target.frame.midX, y: target.frame.midY)
                try await drag(source, to: middle, dwell: false)
                try check(windows.cards.count == 4 && source.frame != position, "real drag updates desktop position")
                app.move(second, to: CGPoint(x: position.minX, y: position.maxY))
                try await drag(source, to: middle, dwell: true)
                try check(windows.cards.count == 3, "release after preview merges windows")
            } else { throw Failure(description: "drag source or target missing") }
            app.stack(first, onto: second)
            try check(windows.cards.count == 2, "three-note stack and separate note")
            try await snap(windows.cards[first], "stack", delay: 460)
            app.showList()
            try await snap(windows.hub, "library")
            app.appearance = "dark"
            try await snap(windows.cards[first], "stack-dark")
            try await snap(windows.hub, "library-dark")
            app.appearance = "light"
            app.hide()
            app.tick(due.addingTimeInterval(600))
            try await snap(windows.cards[first], "overdue")
            try check(app.board.visible.contains(where: { $0.id == first }), "clock change keeps the reading position")
            app.tick(reference.addingTimeInterval(7))
            guard let stack = windows.cards[first], let single = windows.cards[fourth] else {
                throw Failure(description: "stack window missing")
            }
            let initial = app.board
            try await click(stack, x: 224, top: 26)
            try check(app.focusID == first && windows.cards.count == 1 && stack.turnPage == nil,
                      "focus hides other stacks and all preview sheets")
            let slot = windows.freePoint()
            try check(!initial.visible.contains(where: { $0.position == slot }),
                      "focus still reserves space for hidden windows")
            try await snap(stack, "focus")
            try await click(stack, x: 54, top: 26)
            try check(app.focusID == nil && windows.cards.count == 2 && app.board == initial,
                      "exit focus restores all windows without changing the board")
            try wheel(single, -1)
            try wheel(stack, -1, withCommand: true)
            try check(app.board == initial, "single card and modified wheel leave stack alone")
            try wheel(stack, -1)
            try check(windows.cards[second] === stack, "wheel down opens second note in the same panel")
            try await snap(stack, "turn-up", delay: 75)
            try await snap(stack, "turned", delay: 325)
            try wheel(stack, -1)
            try check(windows.cards[third] === stack, "wheel down opens third note")
            try wheel(stack, -1)
            try check(app.board == initial && windows.cards[first] === stack, "three wheel ticks wrap around")
            try wheel(stack, 1)
            try check(windows.cards[third] === stack, "wheel up moves backward")
            try await snap(stack, "turn-down", delay: 75)
            try wheel(stack, -1)
            try await Task.sleep(for: .milliseconds(220))
            try await click(stack, x: 100, top: stack.frame.height - 25)
            try check(windows.cards[third] === stack, "click second preview to jump to third note")
            app.reveal(first, preview: false)
            try await Task.sleep(for: .milliseconds(190))
            try await click(stack, x: 36, top: stack.frame.height - 25)
            try check(app.board.completed.map(\.id) == [third] && windows.cards[first] === stack,
                      "complete an idea in the preview without changing the top card")
            guard let undo = NSApp.windows.first(where: { $0.title == "Votely 操作反馈" && $0.isVisible }) else {
                throw Failure(description: "missing undo banner")
            }
            try await click(undo, x: undo.frame.width - 28, top: undo.frame.height / 2)
            try check(windows.cards[third] === stack && app.board.completed.isEmpty, "undo returns a preview to its stack")
            app.reveal(first, preview: false)
            app.toggleFloat(first)
            try check(windows.cards[first]?.level == .floating && windows.cards[fourth]?.level == WindowManager.desktop, "float only one")
            app.toggleFloat(first)
            try check(windows.cards.count == 2, "unpin restores stack")
            app.tick()
            app.snooze(first)
            try check(app.board.note(first)?.schedule.deadline == due, "snooze keeps deadline")
            if let note = app.board.note(first), let item = Reminder(note) {
                let request = try Alerts.request(for: item, delay: 600)
                try check(Alerts.item(request) == item && request.trigger?.repeats == false, "system request round trip, one-shot")
            } else { throw Failure(description: "missing reminder") }
            app.tick(reference)
            app.complete(first, at: reference)
            try check(!Reminder.upcoming(in: app.board, now: Date()).contains { $0.id == first },
                      "completed reminder is no longer scheduled")
            app.complete(second, at: reference.addingTimeInterval(-5100))
            app.complete(third, at: reference.addingTimeInterval(-86400))
            try check(app.board.completed.map(\.id) == [first, second, third] && windows.cards.count == 1,
                      "ideas and tasks share completion history in reverse time order")
            app.showList()
            try await Task.sleep(for: .milliseconds(180))
            try await click(windows.hub, x: 55, top: windows.hub.frame.height - 24)
            try check(app.page == .completed, "open completed from the list")
            try await snap(windows.hub, "completed")
            app.appearance = "dark"
            try await snap(windows.hub, "completed-dark")
            app.appearance = "light"
            try await click(windows.hub, x: 120, top: 115)
            try check(app.board.completed.count == 3, "reading a completed note does not restore it")
            try await snap(windows.hub, "completed-expanded")
            try await click(windows.hub, x: 120, top: 115)
            try await click(windows.hub, x: 343, top: 121)
            try check(app.board.note(first)?.active == true, "click restore in completed list")
            app.restore(second)
            app.restore(third)
            app.hide()
            app.tick()
            try check(windows.cards.count == 2 && app.board.completed.isEmpty, "restore entire stack")
            app.archive(third)
            try check(app.board.shelved.map(\.id) == [third] && app.board.completed.isEmpty, "shelving is separate")
            app.showList(.archive)
            try await snap(windows.hub, "archive")
            app.restore(third)
            app.hide()
            app.stack(fourth, onto: third)
            try await snap(windows.cards[fourth], "four-pages")
            try check(windows.cards.count == 1, "larger stack uses one desktop window")
            guard let top = windows.cards[fourth] else { throw Failure(description: "larger stack missing") }
            try await click(top, x: 58, top: top.frame.height - 16)
            try check(windows.cards[fourth] == nil && windows.cards.count == 1, "jump to a note beyond two previews")
            app.detach(fourth)
            try check(windows.cards.count == 2, "detach restores separate windows")
            let ambiguous = try create("九点提醒我回电话")
            try await snap(windows.cards[ambiguous], "ambiguous")
            try check(app.board.note(ambiguous)?.schedule.reminder == nil, "no guessed alarm")
            app.ignoreTime(ambiguous)
            try check(app.board.note(ambiguous)?.pendingReason == nil && app.board.note(ambiguous)?.schedule.anchor == nil, "keep only the words")
            let long = try create("这是一个很长的中文句子，确认窗口不会越过屏幕的边缘，而且长文字仍然可以通过编辑入口完整阅读。\n" + String(repeating: "附加说明有很多行。", count: 14))
            try await snap(windows.cards[long], "long")
            app.showList()
            try await snap(windows.hub, "many")
            windows.hub.makeKeyAndOrderFront(nil)
            let captureKey = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control, .option],
                                             timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: windows.hub.windowNumber, context: nil,
                                             characters: "n", charactersIgnoringModifiers: "n",
                                             isARepeat: false, keyCode: Shortcuts.Key.type.code)!
            if locked { windows.hub.sendEvent(captureKey) }
            else { NSApp.postEvent(captureKey, atStart: false) }
            try await Task.sleep(for: .milliseconds(160))
            try check(app.page == .compose && windows.hub.firstResponder is NSTextView, "capture shortcut from focused list")
            app.hide()
            app.compose()
            windows.hub.makeKeyAndOrderFront(nil)
            try await Task.sleep(for: .milliseconds(160))
            guard let textView = windows.hub.firstResponder as? NSTextView else { throw Failure(description: "lost editor focus") }
            textView.setMarkedText("hui", selectedRange: NSRange(location: 3, length: 0),
                                   replacementRange: NSRange(location: NSNotFound, length: 0))
            try check(textView.hasMarkedText(), "marked text is held for the input method")
            textView.insertText("会", replacementRange: textView.markedRange())
            textView.insertNewline(nil)
            try await Task.sleep(for: .milliseconds(90))
            try check(windows.hub.isVisible && textView.string == "会\n", "return inserts newline without saving")
            textView.selectAll(nil)
            textView.deleteBackward(nil)
            textView.insertText("会后给小林回电话", replacementRange: NSRange(location: 0, length: 0))
            try await Task.sleep(for: .milliseconds(100))
            try check(app.editor.draft.text == "会后给小林回电话", "native text entry")
            let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command],
                                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: windows.hub.windowNumber,
                                       context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                                       isARepeat: false, keyCode: 36)!
            log += "Key context: active=\(NSApp.isActive), key=\(windows.hub.isKeyWindow), target=\(key.window === windows.hub), marked=\(textView.hasMarkedText())\n"
            if locked { windows.hub.sendEvent(key) }
            else { NSApp.postEvent(key, atStart: false) }
            try await Task.sleep(for: .milliseconds(180))
            log += "Key result: issue=\(app.editor.issue ?? "-") open=\(windows.hub.isVisible) length=\(app.editor.draft.text.count)\n"
            guard let saved = app.board.active.first, saved.text == "会后给小林回电话",
                  let card = windows.cards[saved.id] else { throw Failure(description: "keyboard save") }
            try check(!windows.hub.isVisible, "command-return pins text and closes editor")
            try await click(card, x: 320, top: 26)
            try check(app.board.note(saved.id)?.isFloating == true, "click desktop pin control")
            try await click(card, x: 300, top: card.frame.height - 28)
            try check(app.board.note(saved.id)?.isCompleted == true, "complete floating idea using its button")
            let loaded = try app.file.read()
            try check(loaded == app.board, "board and positions survived disk round trip")
            let input = folder.appendingPathComponent("voice.aiff")
            if FileManager.default.fileExists(atPath: input.path) {
                do {
                    let text = try await VoiceSession.replay(input)
                    log += "Synthetic speech: \(text)\n"
                    let day = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))!
                    let plan = MandarinTime.parse(text, now: Date()).schedule
                    try check(plan.reminder == day.addingTimeInterval(59400) && plan.deadline == day.addingTimeInterval(61200),
                              "synthetic speech → 16:30 reminder · 17:00 deadline")
                    app.compose()
                    let oldCount = app.board.notes.count
                    app.voice.onResult?(text, true)
                    try check(!windows.hub.isVisible && app.board.notes.count == oldCount + 1 &&
                              app.board.notes.first?.schedule == plan, "release voice shortcut pins transcript")
                    if let id = app.board.notes.first?.id {
                        try await snap(windows.cards[id], "speech")
                    }
                    app.compose()
                    app.editor.type("手动输入")
                    app.voice.onResult?("继续口述", true)
                    try check(app.editor.draft.text == "手动输入\n继续口述" && windows.hub.isVisible, "typed draft never auto-pins")
                    app.discard()
                    let after = try await VoiceSession.replay(folder.appendingPathComponent("after.aiff"))
                    log += "Synthetic speech: \(after)\n"
                    app.compose()
                    let started = Date()
                    app.voice.onResult?(after, true)
                    guard let timed = app.board.notes.first, let alert = timed.schedule.reminder else {
                        throw Failure(description: "spoken delay did not schedule")
                    }
                    try check(timed.text == "给花浇水" && abs(alert.timeIntervalSince(started) - 1800) < 2,
                              "spoken note then half an hour sets reminder and cleans title")
                    let week = try await VoiceSession.replay(folder.appendingPathComponent("week.aiff"))
                    log += "Synthetic speech: \(week)\n"
                    app.compose()
                    let nextWeek = Calendar.current.date(byAdding: .day, value: 7, to: Date())!
                    app.voice.onResult?(week, true)
                    guard let photo = app.board.active.first, let reminder = photo.schedule.reminder else {
                        throw Failure(description: "spoken week did not schedule")
                    }
                    try check(abs(reminder.timeIntervalSince(nextWeek)) < 2 && photo.schedule.repetition == nil &&
                              photo.text.contains("照片") && photo.edgeSignal(at: Date()) == .distant,
                              "one spoken week produces one distant reminder, not a weekly series")
                    let before = try await VoiceSession.replay(folder.appendingPathComponent("before.aiff"))
                    log += "Synthetic speech: \(before)\n"
                    app.compose()
                    app.editor.type("把报价单发给小林")
                    app.voice.onResult?(before, true)
                    let expected = Calendar.current.date(bySettingHour: 16, minute: 45, second: 0, of: day)!
                    let boundary = Calendar.current.date(bySettingHour: 17, minute: 0, second: 0, of: day)!
                    try check(windows.hub.isVisible && app.editor.schedule.reminder == expected &&
                              app.editor.schedule.deadline == boundary &&
                              app.editor.draft.text == "把报价单发给小林", "spoken boundary fills the reminder and deadline")
                    try await snap(windows.hub, "spoken-preview")
                    app.editor.beginTiming()
                    try await snap(windows.hub, "spoken-time")
                    app.save(app.editor)
                    guard let updated = app.board.notes.first, updated.schedule.reminder == expected, updated.schedule.deadline == boundary,
                          updated.text == "把报价单发给小林" else { throw Failure(description: "spoken boundary save") }
                    try await snap(windows.cards[updated.id], "spoken-card")
                    app.compose(fourth, timing: true)
                    let deadline = app.editor.schedule.deadline
                    app.voice.onResult?(before, true)
                    try check(app.editor.draft.target == fourth && app.editor.schedule.reminder == expected &&
                              app.editor.schedule.deadline == deadline && app.editor.draft.text == "核对采样计划",
                              "voice sets reminder on an existing note with the clock already open")
                    app.save(app.editor)
                    let disk = try app.file.read()
                    try check(disk == app.board && disk.note(fourth)?.schedule.reminder == expected,
                              "merged time survives relaunch")
                    let meeting = try await VoiceSession.replay(folder.appendingPathComponent("meeting.aiff"))
                    log += "Synthetic speech: \(meeting)\n"
                    app.compose()
                    app.voice.onResult?(meeting, false)
                    let early = Calendar.current.date(bySettingHour: 14, minute: 30, second: 0, of: day)!
                    try check(app.editor.schedule.reminder == early && app.editor.schedule.deadline == nil &&
                              app.editor.draft.text.contains("开会"), "meeting lead time is not a deadline")
                    app.discard()
                    let repeated = try await VoiceSession.replay(folder.appendingPathComponent("repeat.aiff"))
                    log += "Synthetic speech: \(repeated)\n"
                    app.compose()
                    app.voice.onResult?(repeated, true)
                    guard let weekly = app.board.active.first, weekly.schedule.repetition == .weekly,
                          let hour = weekly.schedule.reminder else {
                        throw Failure(description: "spoken weekly rule")
                    }
                    try check(Calendar.current.component(.hour, from: hour) == 16 &&
                              Calendar.current.component(.weekday, from: hour) == 6, "speech → weekly Friday at 16:00")
                    let split = try await VoiceSession.replay(folder.appendingPathComponent("split.aiff"))
                    log += "Synthetic speech: \(split)\n"
                    let countBefore = app.board.active.count
                    app.compose()
                    app.voice.onResult?(split, false)
                    try check(app.editor.draft.splitRows?.count == 3 && app.board.active.count == countBefore &&
                              windows.hub.isVisible, "partial or click-to-edit speech waits for confirmation")
                    try await snap(windows.hub, "spoken-split")
                    app.editor.cancelSplit()
                    try check(app.editor.draft.text == split && app.editor.draft.splitRows == nil, "cancel split restores exact transcript")
                    app.discard()
                    let example = try await VoiceSession.replay(folder.appendingPathComponent("example.aiff"))
                    log += "Synthetic speech: \(example)\n"
                    app.compose()
                    app.voice.onResult?(example, true)
                    let splitNotes = Array(app.board.active.prefix(2))
                    try check(example.contains("买牛奶") && app.editor.draft.splitRows == nil &&
                              app.board.active.count == countBefore + 2 && splitNotes[0].group == splitNotes[1].group &&
                              splitNotes[0].text.contains("买牛奶") && splitNotes[1].text.contains("取快递") &&
                              !windows.hub.isVisible, "release creates two ordered cards without a second confirmation")
                    try check(app.undoCapture(splitNotes) == 2 && app.board.active.count == countBefore, "undo only the new stack")
                    app.compose()
                    app.editor.type("还有一件事")
                    app.voice.onResult?(example, true)
                    try check(app.editor.draft.splitRows != nil && app.board.active.count == countBefore &&
                              windows.hub.isVisible, "dictating into a draft keeps a preview")
                    app.discard()
                } catch VoiceIssue.model { log += "SKIP  zh-CN model unavailable\n" }
            } else { log += "SKIP  Tingting voice unavailable\n" }
            app.compose()
            app.editor.type("整理收件箱")
            app.editor.beginTiming()
            let nextNine = Calendar.current.nextDate(after: Date(), matching: DateComponents(hour: 9, minute: 0, second: 0),
                                                     matchingPolicy: .nextTime)!
            app.editor.setReminder(nextNine)
            try await Task.sleep(for: .milliseconds(180))
            try await click(windows.hub, x: 244, top: 212)
            try check(app.editor.schedule.repetition == .weekdays, "choose weekdays with the segmented control")
            try await snap(windows.hub, "repeat")
            app.save(app.editor)
            guard let repeating = app.board.active.first, let record = Reminder(repeating) else {
                throw Failure(description: "repeating reminder not saved")
            }
            let slots = record.requests(at: Date())
            try check(slots.count == 5, "weekday rule schedules five slots")
            for slot in slots {
                let request = try Alerts.request(for: slot, delay: 100)
                let trigger = request.trigger as? UNCalendarNotificationTrigger
                try check(trigger?.repeats == true && trigger?.nextTriggerDate() != nil &&
                          trigger?.dateComponents.weekday == slot.pattern?.weekday && Alerts.item(request) == slot,
                          "calendar trigger round-trip day \(slot.pattern?.weekday ?? -1)")
            }
            try await snap(windows.cards[repeating.id], "repeating-card")
            app.setFocus(repeating.id)
            let activeCount = app.board.active.count
            app.complete(repeating.id)
            try check(app.focusID == nil && app.board.active.count == activeCount &&
                      app.board.note(repeating.id)?.nextOccurrenceID != nil, "complete one cycle and exit focus")
            app.restore(repeating.id)
            try check(app.board.active.count == activeCount && app.board.note(repeating.id)?.active == true,
                      "undo completion does not duplicate a repeat")
            app.compose()
            app.editor.type("给花浇水，十分钟后提醒我；明天下午五点前交稿；买牛奶")
            try await snap(windows.hub, "split-hint")
            try await click(windows.hub, x: 116, top: 185)
            try check(app.editor.draft.splitRows?.count == 3, "mouse opens split preview")
            app.editor.draft.splitRows?[2] = "给录音笔买电池"
            try await snap(windows.hub, "split")
            app.hide()
            app.compose()
            try check(app.editor.draft.splitRows?[2] == "给录音笔买电池", "edited preview survives closing panel")
            try await Task.sleep(for: .milliseconds(170))
            try await click(windows.hub, x: 365, top: windows.hub.frame.height - 32)
            guard let primary = app.board.active.first, primary.text == "给花浇水" else {
                throw Failure(description: "confirm split")
            }
            let separated = app.board.members(of: primary)
            try check(separated.map(\.text) == ["给花浇水","交稿","给录音笔买电池"] &&
                      separated[0].schedule.reminder != nil && separated[1].schedule.deadline != nil &&
                      separated[2].schedule.anchor == nil, "three independent schedules and original order")
            try await snap(windows.cards[primary.id], "split-stack")

            let calendar = Calendar.current
            let year = calendar.component(.year, from: Date()) + 1
            let raw = "\(year)年1月8号要做ppt汇报"
            let morning = calendar.date(from: DateComponents(year: year, month: 1, day: 8, hour: 9))!
            let end = calendar.date(from: DateComponents(year: year, month: 1, day: 9))!
            let schedule = Schedule(reminder: morning, deadline: end, allDay: true)
            app.compose()
            app.editor.type(raw)
            try check(app.editor.parsed.text == "做ppt汇报" && app.editor.schedule == schedule,
                      "typed task previews the morning reminder and all-day due date")
            try await snap(windows.hub, "typed-preview")
            app.save(app.editor)
            let disk = try app.file.read()
            guard let task = disk.active.first, task.original == raw, task.schedule == schedule else {
                throw Failure(description: "typed calendar task did not survive save")
            }
            try await snap(windows.cards[task.id], "typed-paper")
            app.editInPlace(task.id)
            app.inlineEditor?.type("\(year)年2月9日做ppt汇报")
            try check(app.finishInline() && app.board.note(task.id)?.schedule == schedule, "title edits preserve chosen times")
            app.complete(task.id)
            let untimed = try create("准备讲稿")
            app.editInPlace(untimed)
            app.inlineEditor?.type(raw)
            try await snap(windows.cards[untimed], "typed-inline")
            try check(app.finishInline() && app.board.note(untimed)?.schedule == schedule &&
                      app.board.note(untimed)?.text == "做ppt汇报", "inline task recognizes the same two times")
            app.complete(untimed)
            let literal = try create("汇报原文")
            app.editInPlace(literal)
            app.inlineEditor?.type(raw)
            app.inlineEditor?.keepInlineText = true
            try check(app.finishInline() && app.board.note(literal)?.text == raw &&
                      app.board.note(literal)?.schedule == Schedule(), "inline keep text dismisses the suggested schedule")
            app.complete(literal)
        }

        func checkExampleStack() async throws {
            let existing = app.board
            app.installExamplesIfNeeded()
            let demos = app.board.active.filter { $0.example != nil }
            guard let demo = demos.first, let demoWindow = windows.cards[demo.id] else {
                throw Failure(description: "example stack missing")
            }
            try check(demos.count == 3 && app.board.members(of: demo) == demos &&
                      demos.allSatisfy { $0.schedule.anchor == nil }, "one quiet stack of three examples")
            try await snap(demoWindow, "welcome")
            try check(windows.freePoint(stacked: true) != demo.position, "split stacks do not replace the tutorial")
            try await turn(demoWindow, -1, "next-1")
            try await snap(demoWindow, "welcome-2", delay: 410)
            try await turn(demoWindow, -1, "next-2")
            try await snap(demoWindow, "welcome-3", delay: 400)
            try check(windows.cards[demos[2].id] === demoWindow, "two turns reach third example")
            try await turn(demoWindow, 1, "previous-1")
            try await Task.sleep(for: .milliseconds(360))
            try check(windows.cards[demos[1].id] === demoWindow, "reverse turn returns to second example")
            let afterPaging = app.board
            app.installExamplesIfNeeded()
            try check(app.board == afterPaging, "relaunch preserves the tutorial reading position")
            try await turn(demoWindow, 1, "previous-2")
            try await Task.sleep(for: .milliseconds(365))
            try await click(demoWindow, x: 132, top: demoWindow.frame.height - 130)
            try check(app.board.active == existing.active && app.board.completed == existing.completed,
                      "hiding examples leaves all personal notes and history intact")
            app.installExamplesIfNeeded()
            try check(app.board.active == existing.active, "closed tutorial stays closed on relaunch")
            app.installExamplesIfNeeded(force: true)
            try check(app.board.active.filter { $0.example != nil }.count == 3 &&
                      app.board.notes.count == existing.notes.count + 3, "replay reuses the sample cards")
            guard let replay = windows.cards[demos[0].id] else { throw Failure(description: "missing replay") }
            try wheel(replay, -1)
            try await Task.sleep(for: .milliseconds(195))
            try await click(replay, x: 36, top: replay.frame.height - 25)
            try check(app.board.note(demos[0].id)?.isCompleted == true &&
                      windows.cards[demos[1].id] === replay && app.board.note(demos[2].id)?.active == true,
                      "quick checkmark after turning completes only the lower preview")
            app.restore(demos[0].id)
            try check(app.board.active == existing.active + app.board.active.filter { $0.example != nil } &&
                      app.board.completed == existing.completed, "undo restores tutorial and personal history")
        }

        do {
            try check(app.testing && app.board.notes.isEmpty && app.alerts == nil, "isolated workspace")
            try check(windows.statusInstalled, "menu bar item has an icon")
            let micBefore = AVCaptureDevice.authorizationStatus(for: .audio)
            let center = UNUserNotificationCenter.current()
            let noticesBefore = await center.notificationSettings().authorizationStatus
            let requestsBefore = await center.pendingNotificationRequests().count
            try check(app.file.url.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL, "temporary data location")
            let environment = ProcessInfo.processInfo.environment
            if environment["VOTELY_CHECK_LANGUAGE"] == "en", environment["VOTELY_CHECK_MODE"] != "--check-english" {
                app.setLanguage(.english)
            }
            switch environment["VOTELY_CHECK_MODE"] {
            case "--check-interactions":
                let suite = InteractionChecks(app: app, windows: windows)
                defer { log += suite.report }
                try await suite.run(create: create, snap: snap, click: click)
            case "--check-english":
                let suite = EnglishChecks(app: app, windows: windows)
                defer { log += suite.report }
                try await suite.run(create: create, snap: snap, click: click, key: key)
            case "--check-wheel":
                let suite = WheelChecks(app: app, windows: windows)
                defer { log += suite.report }
                try await suite.run(create: create, snap: snap, click: click, key: key)
            case "--check-guide":
                let suite = GuideChecks(app: app, windows: windows, folder: folder)
                defer { log += suite.report }
                try await suite.run(snap: snap, click: click, wheel: wheel)
            case "--check-controls":
                try await checkControls()
            case "--check-minute":
                try await checkRealMinute()
            case "--check-paper":
                let suite = PaperChecks(app: app, windows: windows, folder: folder)
                defer { log += suite.report }
                try await suite.run(create: create, snap: snap, click: click, key: key, drag: drag)
            case "--check-stack":
                _ = try create("保留这张已有的便签")
                try await checkExampleStack()
            default:
                try await checkDesktop()
                try await checkExampleStack()
            }
            try check(AVCaptureDevice.authorizationStatus(for: .audio) == micBefore, "no microphone prompt")
            let notificationsAfter = await center.notificationSettings().authorizationStatus
            let requestsAfter = await center.pendingNotificationRequests().count
            try check(notificationsAfter == noticesBefore && requestsBefore == requestsAfter,
                      "no permission request or real scheduled test notifications")
            log += "PASS\n"
        } catch { log += "FAIL  \(error)\n" }
        try? log.write(to: path, atomically: true, encoding: .utf8)
    }
}
#endif
