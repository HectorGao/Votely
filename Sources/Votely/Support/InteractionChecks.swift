#if DEBUG
import AppKit
import VotelyCore

@MainActor final class InteractionChecks: NSObject {
    let app: Workspace
    let windows: WindowManager
    var report = ""
    init(app: Workspace, windows: WindowManager) {
        self.app = app
        self.windows = windows
    }
    private func check(_ ok: Bool, _ label: String) throws {
        guard ok else { throw Smoke.Failure(description: label) }
        report += "OK  \(label)\n"
    }

    private weak var tracking: NSMenu?
    @objc private func selectDelete(_ notice: Notification) {
        guard let menu = notice.object as? NSMenu else { return }
        tracking = menu
        RunLoop.main.perform(inModes: [.eventTracking, .default]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let menu = self.tracking else { return }
                self.report += "context menu: \(menu.items.map(\.title))\n"
                let index = menu.indexOfItem(withTitle: L("删除"))
                if index >= 0 { menu.performActionForItem(at: index) }
                menu.cancelTracking()
            }
        }
    }

    private func deleteFromMenu() async throws {
        NotificationCenter.default.addObserver(self, selector: #selector(selectDelete(_:)),
            name: NSMenu.didBeginTrackingNotification, object: nil)
        defer { NotificationCenter.default.removeObserver(self) }
        let panel = windows.hub
        for type in [NSEvent.EventType.rightMouseDown, .rightMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: CGPoint(x: 143, y: panel.frame.height - 108),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                context: nil, eventNumber: 2, clickCount: 1, pressure: 1)!
            NSApp.postEvent(event, atStart: false)
        }
        try await Task.sleep(for: .milliseconds(520))
    }

    private func press(_ down: NSEvent.ModifierFlags, _ up: NSEvent.ModifierFlags, right: Bool = false) async throws {
        guard let button = windows.testStatusButton, let host = button.window else {
            throw Smoke.Failure(description: "no status button")
        }
        let at = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        let downType: NSEvent.EventType = right ? .rightMouseDown : .leftMouseDown
        let upType: NSEvent.EventType = right ? .rightMouseUp : .leftMouseUp
        for (kind, flags) in [(downType, down), (upType, up)] {
            guard let event = NSEvent.mouseEvent(with: kind, location: at, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: host.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: kind == downType ? 1 : 0) else {
                throw Smoke.Failure(description: "no status mouse event")
            }
            NSApp.postEvent(event, atStart: false)
        }
        try await Task.sleep(for: .milliseconds(480))
        report += "status \(down.rawValue)→\(up.rawValue) hidden=\(app.desktopHidden) hub=\(windows.hub.isVisible) cards=\(windows.cards.count)\n"
    }

    private func checkHelp(on host: NSWindow) async throws {
        func find(_ view: NSView) -> HelpAnchor? {
            if let v = view as? HelpAnchor, v.caption == L("设置时间"), !v.visibleRect.isEmpty { return v }
            return view.subviews.lazy.compactMap { find($0) }.first
        }
        guard let view = host.contentView.flatMap(find) else {
            throw Smoke.Failure(description: "missing time help anchor")
        }
        let old = host.frame.origin
        defer {
            HoverHelp.shared.cancel()
            host.setFrameOrigin(old)
        }
        let center = host.convertPoint(toScreen: view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil))
        let start = NSEvent.mouseLocation
        host.setFrameOrigin(NSPoint(x: old.x + start.x - center.x, y: old.y + start.y - center.y))
        try await Task.sleep(for: .milliseconds(240))
        let point = view.convert(host.convertPoint(fromScreen: start), from: nil)
        let hit = NSWindow.windowNumber(at: start, belowWindowWithWindowNumber: 0) == host.windowNumber
        try check(view.trackingAreas.contains(where: { $0.options.contains(.activeAlways) && view.bounds.contains($0.rect) }) &&
                  view.hitTest(point) == nil, "non-activating panel tracks hover without intercepting clicks")
        guard hit, view.bounds.contains(point), view.visibleRect.contains(point) else {
            report += "SKIP  pointer outside the test window or session locked\n"
            return
        }
        // Bring the isolated card to the pointer, never move the user's mouse.
        try await Task.sleep(for: .milliseconds(430))
        try check(HoverHelp.shared.panel == nil, "brief hover shows nothing")
        try await Task.sleep(for: .milliseconds(1150))
        let end = view.convert(host.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        report += "hover \(point)→\(end), bounds \(view.bounds) user motion \(NSEvent.mouseLocation != start)\n"
        if !view.bounds.contains(end), NSEvent.mouseLocation != start {
            report += "SKIP  mouse moved during hover\n"
            return
        }
        guard let bubble = HoverHelp.shared.panel, let content = bubble.contentView else {
            throw Smoke.Failure(description: "no tracking-area tooltip")
        }
        let bounds = content.bounds
        report += "bubble \(bubble.title) \(bounds.size)\n"
        if let bitmap = content.bitmapImageRepForCachingDisplay(in: bounds) {
            content.cacheDisplay(in: bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to:
                app.file.url.deletingLastPathComponent().appendingPathComponent("tooltip.png"))
        }
        try check(bubble.isVisible && !bubble.isKeyWindow && bubble.ignoresMouseEvents &&
                  bubble.title == L("设置时间") && bounds.width < 150 && bounds.height > 18 && bounds.height < 38,
                  "hover shows a short localized hint and keeps focus")
        host.setFrameOrigin(NSPoint(x: host.frame.origin.x - 48, y: host.frame.origin.y))
        try await Task.sleep(for: .milliseconds(500))
        report += "after leaving \(view.convert(host.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)) view \(view.bounds) panel \(HoverHelp.shared.panel?.title ?? "-")\n"
        try check(HoverHelp.shared.panel == nil, "leaving the icon dismisses the hint")
    }

    func run(create: (String, Schedule?) throws -> UUID,
             snap: (NSWindow?, String, Int) async throws -> Void,
             click: (NSWindow, CGFloat, CGFloat, Int) async throws -> Void) async throws {
        let first = try create("取快递", nil)
        app.hide()
        try await Task.sleep(for: .milliseconds(300))
        try await press([], [])
        try check(windows.hub.isVisible && !app.desktopHidden && app.page == .list, "plain click opens the list")
        app.hide()
        try await press([.option, NSEvent.ModifierFlags(rawValue: 0x20)], .option)
        try check(!windows.hub.isVisible && app.desktopHidden && windows.cards.isEmpty, "Option-click hides the notes")
        try await press([.option, NSEvent.ModifierFlags(rawValue: 0x40)], [])
        try check(!windows.hub.isVisible && !app.desktopHidden && windows.cards[first]?.isVisible == true,
                  "releasing Option before mouse-up still restores the desktop")
        try await press([], [], right: true)
        try check(windows.hub.isVisible && app.page == .compose, "right click opens a new note")
        app.discard()
        try await press([], [])
        try await press(.option, [])
        try check(!windows.hub.isVisible && app.desktopHidden, "Option-click from the list clears the desktop")
        try await press(.option, .option)
        try check(!windows.hub.isVisible && windows.cards.count == 1, "exactly one toggle per Option press")
        if let card = windows.cards[first] { try await checkHelp(on: card) }
        app.complete(first)
        app.showList(.completed)
        try await snap(windows.hub, "before-delete", 275)
        try await deleteFromMenu()
        try check(app.board.note(first) == nil && (try app.file.read().note(first)) == nil, "right click deletes the completed record on disk")
        try await snap(windows.hub, "after-delete", 250)
        guard let toast = windows.testToast else { throw Smoke.Failure(description: "no Undo") }
        try await click(toast, toast.frame.width - 27, toast.frame.height / 2, 1)
        try check(app.board.completed.map(\.id) == [first], "Undo restores to Completed, not the desktop")
        app.hide()
    }
}
#endif
