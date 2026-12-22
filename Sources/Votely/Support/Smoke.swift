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
        func check(_ test: Bool, _ label: String) throws {
            if !test { throw Failure(description: label) }
            log += "OK  " + label + "\n"
        }
        func snap(_ panel: Panel?, _ name: String, delay: Int = 155) async throws {
            try await Task.sleep(for: .milliseconds(delay))
            guard let panel, panel.isVisible, let content = panel.contentView else {
                throw Failure(description: "No window: " + name)
            }
            content.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
            let size = content.bounds
            try check(size.width >= 300 && size.width < 500 && size.height > 100 && size.height < 750,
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
        func click(_ window: NSWindow, x: CGFloat, top: CGFloat) async throws {
            let location = CGPoint(x: x, y: window.frame.height - top)
            for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(with: kind, location: location,
                    modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: kind == .leftMouseDown ? 1 : 0) else {
                    throw Failure(description: "cannot create test click")
                }
                NSApp.postEvent(event, atStart: false)
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        func wheel(_ panel: Panel, _ amount: Int32, withCommand: Bool = false) throws {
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
            guard ProcessInfo.processInfo.environment["VOTELY_CHECK_STACK"] == "1",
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
            try check(windows.hub.isKeyWindow, "panel owns keyboard focus")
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
            try check(windows.cards.values.allSatisfy { $0.level == WindowManager.desktop }, "default below normal windows")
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
            try await snap(windows.cards[first], "stack")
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
            NSApp.postEvent(captureKey, atStart: false)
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
            NSApp.postEvent(key, atStart: false)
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
                    let before = try await VoiceSession.replay(folder.appendingPathComponent("before.aiff"))
                    log += "Synthetic speech: \(before)\n"
                    app.compose()
                    app.editor.type("把报价单发给小林")
                    app.voice.onResult?(before, true)
                    let expected = Calendar.current.date(bySettingHour: 16, minute: 45, second: 0, of: day)!
                    try check(windows.hub.isVisible && app.editor.schedule.reminder == expected &&
                              app.editor.draft.text == "把报价单发给小林", "spoken boundary after typing fills time only")
                    try await snap(windows.hub, "spoken-preview")
                    app.editor.beginTiming()
                    try await snap(windows.hub, "spoken-time")
                    app.save(app.editor)
                    guard let updated = app.board.notes.first, updated.schedule.reminder == expected,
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
                    app.voice.onResult?(split, true)
                    try check(app.editor.draft.splitRows?.count == 3 && app.board.active.count == countBefore &&
                              windows.hub.isVisible, "spoken list waits for confirmation before creating cards")
                    try await snap(windows.hub, "spoken-split")
                    app.editor.cancelSplit()
                    try check(app.editor.draft.text == split && app.editor.draft.splitRows == nil, "cancel split restores exact transcript")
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
            if ProcessInfo.processInfo.environment["VOTELY_CHECK_STACK"] == "1" {
                _ = try create("保留这张已有的便签")
            } else {
                try await checkDesktop()
            }
            try await checkExampleStack()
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
