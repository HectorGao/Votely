import AppKit
import SwiftUI
import VotelyCore

/// Only the cards picked up during one continuous hold. A release is the
/// single commit point. Returning to the start cancels even on a non-key panel.
struct PaperPickup {
    let source: UUID
    let start: CGPoint
    let home: CGRect
    var collected: [UUID] = []
    var returning = false

    func nearStart(_ point: CGPoint) -> Bool {
        hypot(point.x - start.x, point.y - start.y) < 26 ||
            (!collected.isEmpty && home.insetBy(dx: 10, dy: 8).contains(point))
    }
}

@MainActor
final class WindowManager {
    let workspace: Workspace
    let hub = Panel("Votely", editable: true)
    let reminderPanel = Panel(L("Votely 到点提醒"))
    var settingsWindow: NSWindow?
    var guideWindow: GuideWindow?
    private var lastSymbol: VotelySymbol.State?
    private(set) var showingUpdater = false
    private var presentedReminder: Note?
    private var reminderCount = 0
    private(set) var flights: [UUID: NSPanel] = [:]
    private let menuTransition = DisplayTransition()
    private(set) var cards: [UUID: Panel] = [:]
    private var status: NSStatusItem?
    private var toastPanel: Panel?
    private var toastTimeout: Task<Void,Never>?
    private var previewTimeout: Task<Void,Never>?
    private var previewID: UUID?
    private var hoverTimer: Task<Void,Never>?
    private var hovered: UUID?
    private var shookLoose = false
    private var gatherOnRelease = false
    let motion = PaperMotion()
    var reduceMotion: Bool { workspace.reduceMotion }
    static let desktop = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)

    init(_ workspace: Workspace) {
        self.workspace = workspace
        workspace.windows = self
        hub.level = .floating
        hub.shortcut = { [weak workspace] key, pressed in workspace?.shortcut(key, pressed: pressed) }
        hub.escape = { [weak workspace] in
            guard let workspace else { return }
            if workspace.page == .compose, workspace.editor.draft.splitRows != nil {
                workspace.editor.cancelSplit()
            } else if workspace.page == .compose, workspace.editor.timing, workspace.voice.phase == .ready {
                workspace.editor.cancelTiming()
            } else { workspace.hide() }
        }
        hub.commit = { [weak workspace] in
            if let workspace, workspace.page == .compose { workspace.save(workspace.editor) }
        }
        hub.lostFocus = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, !self.workspace.testing, self.hub.isVisible, !self.hub.isKeyWindow,
                      self.workspace.voice.phase == .ready, self.hub.attachedSheet == nil else { return }
                _ = self.workspace.flush()
                self.closeHub()
            }
        }
        hub.showContent(Hub(workspace: workspace), top: anchor(width: 396))
        styleChanged()
    }

    func installStatus(target: AnyObject, action: Selector) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = target
        item.button?.action = action
        item.button?.setAccessibilityLabel(L("Votely 便签"))
        // Use the press, just like opening a menu. Option may already be
        // released by the time AppKit finishes tracking the mouse button.
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        status = item
        updateStatus()
    }

    func updateStatus() {
        guard let button = status?.button else { return }
        let state: VotelySymbol.State
        if workspace.voice.phase == .listening { state = .recording }
        else if workspace.availableVersion != nil { state = .update }
        else if workspace.desktopHidden { state = .hidden }
        else if workspace.focusID != nil { state = .focus }
        else if workspace.board.active.contains(where: { $0.section(at: workspace.now) == .attention }) {
            state = .attention
        } else { state = .ready }
        if state != lastSymbol {
            let image = VotelySymbol.menuImage(state)
            image.accessibilityDescription = L(state.description)
            button.image = image
            button.setAccessibilityLabel(L(state.description))
            lastSymbol = state
        }
        let action = workspace.availableVersion.map { L("Votely %@ 可用，点按查看更新", $0) }
            ?? L("Votely · 点按查看便签")
        let gesture = workspace.desktopHidden ? L("按住 ⌥ 点按显示便签，右键新建") : L("按住 ⌥ 点按收起便签，右键新建")
        let hint = action + "\n" + gesture
        if button.toolTip != hint { button.toolTip = hint }
    }

    var statusInstalled: Bool { status?.button?.image?.isTemplate == true }

    func languageChanged() {
        lastSymbol = nil
        dismissToast()
        settingsWindow?.title = L("Votely 设置")
        guideWindow?.title = L("Votely 新手引导")
        reminderPanel.title = L("Votely 到点提醒")
        for panel in cards.values { panel.title = L("Votely 便签") }
        refresh()
        if hub.isVisible { hub.measure() }
    }
    #if DEBUG
    var statusIcon: NSImage? { status?.button?.image }
    var testStatusButton: NSStatusBarButton? { status?.button }
    var testToast: Panel? { toastPanel }
    #endif

    func styleChanged() {
        switch workspace.appearance {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }

    func refresh(turn: StackDirection? = nil, move: PaperMove? = nil) {
        refreshReminder()
        let animate = reduceMotion ? nil : move
        let previousTops = animate == nil ? [:] : cards.mapValues(\.top)
        if animate != nil || turn != nil || workspace.desktopHidden || workspace.focusID != nil { motion.stop() }
        let items = workspace.desktop.filter { guideWindow?.initial != true || $0.example == nil }
        let ids = Set(items.map(\.id))
        if let id = workspace.draggingID, !ids.contains(id) { cancelDrag(id) }
        var retiring = cards.filter { !ids.contains($0.key) }
        cards = cards.filter { ids.contains($0.key) }
        for item in items.reversed() {
            // Retain the NSPanel (and its gesture state) through a page turn.
            // Otherwise AppKit can deliver the rest of the swipe to another app.
            let card: Panel
            var previous: UUID?
            if let existing = cards[item.id] {
                card = existing
            } else if let old = retiring.first(where: { $0.value.stackKey == item.groupKey }) {
                card = old.value
                previous = old.key
                retiring[old.key] = nil
                if previewID == old.key { previewID = item.id }
            } else {
                card = Panel(L("Votely 便签"))
            }
            let peers = workspace.focusID == nil ? workspace.board.members(of: item).filter { $0.id != item.id } : []
            if card.inTransit && item.id != workspace.draggingID && card.requestedTop != item.position {
                motion.interrupt(card)
            }
            card.stackKey = item.groupKey
            let inline = workspace.inlineEditor?.draft.target == item.id
            // Do not rebuild an active text view on a timer, permission change
            // or another card's update. This also preserves IME composition.
            if inline && card.editable && previous == nil {
                card.showPaper(item, others: peers, motion: nil, workspace: workspace)
                cards[item.id] = card
                continue
            }
            card.editable = inline
            card.commit = nil
            card.escape = nil
            card.lostFocus = nil
            card.turnPage = nil
            if inline {
                card.commit = { [weak workspace] in workspace?.finishInline() }
                card.escape = { [weak workspace] in workspace?.finishInline(cancel: true) }
                card.lostFocus = { [weak workspace, weak card, weak local = workspace.inlineEditor] in
                    Task { @MainActor in
                        // A date field or a different app can take keyboard
                        // focus mid-adjustment. That isn't a request to save
                        // or collapse the clock. Text still saves on blur.
                        guard let workspace, let local, !local.timing, workspace.inlineEditor === local,
                              card?.isKeyWindow != true, card?.attachedSheet == nil,
                              NSApp.keyWindow?.parent !== card else { return }
                        workspace.finishInline()
                    }
                }
            } else if !peers.isEmpty {
                card.turnPage = { [weak workspace, id = item.id] direction in
                    guard let workspace, workspace.draggingID == nil, workspace.paperSize.resizingID == nil else { return }
                    workspace.cycle(id, direction: direction)
                }
            }
            let motion: PageTurn?
            if let turn, let previous, let old = peers.first(where: { $0.id == previous }),
               !reduceMotion {
                motion = PageTurn(from: old, direction: turn)
            } else { motion = nil }
            // A drag has a transient frame until the user releases the mouse.
            if item.id != workspace.draggingID || move != nil {
                card.showPaper(item, others: peers, motion: motion, workspace: workspace)
            }
            card.level = item.id == workspace.draggingID ? .floating : level(for: item)
            if !card.isVisible { card.orderFrontRegardless() }
            cards[item.id] = card
        }
        if let animate {
            motion.play(animate, from: previousTops, cards: cards, retiring: retiring)
        }
        for panel in retiring.values where !motion.isGathering(panel) {
            if panel.inTransit { motion.interrupt(panel) }
            panel.orderOut(nil)
        }
        updateStatus()
    }

    /// Sparkle's install offer is an ordinary window. While the user is
    /// interacting with it, keep Votely's own floating windows out of its way.
    /// Never change their saved pin preferences or demote an actual reminder.
    func setShowingUpdater(_ visible: Bool) {
        guard showingUpdater != visible else { return }
        showingUpdater = visible
        if visible { closeHub(); dismissToast() }
        settingsWindow?.level = visible ? Self.desktop : .floating
        guideWindow?.level = visible ? Self.desktop : GuideWindow.presentationLevel
        updateLevels()
    }

    private func level(for item: Note) -> NSWindow.Level {
        if showingUpdater { return Self.desktop }
        return workspace.isOnTop(item) || workspace.inlineEditor?.draft.target == item.id ||
            item.id == previewID ? .floating : Self.desktop
    }

    func updateLevels() {
        previewTimeout?.cancel()
        previewID = nil
        for (id, panel) in cards {
            guard let item = workspace.board.note(id) else { continue }
            panel.level = level(for: item)
            if panel.level == .floating { panel.orderFrontRegardless() }
        }
        if hub.isVisible { hub.orderFrontRegardless() }
        if settingsWindow?.isKeyWindow == true { settingsWindow?.orderFrontRegardless() }
        if reminderPanel.isVisible { reminderPanel.orderFrontRegardless() }
    }

    // Only the little paper copies travel. The real panels keep their desktop
    // coordinates, hit targets and stack membership through a rapid reversal.
    func changeVisibility(hidden: Bool) {
        motion.finish()
        menuTransition.stop()
        var previous = flights
        flights.removeAll()
        for panel in cards.values { panel.alphaValue = 1 }
        previewTimeout?.cancel()
        clearPreview()
        guard !reduceMotion else {
            for flight in previous.values { flight.orderOut(nil) }
            refresh()
            return
        }
        let anchor = status?.button?.window?.frame
        let screen = NSScreen.main?.frame ?? .zero
        let center = CGPoint(x: anchor?.midX ?? screen.midX, y: anchor?.midY ?? screen.maxY - 12)
        if !hidden { refresh() }
        var destinations: [(panel: NSPanel, from: CGRect, to: CGRect, opacity: CGFloat)] = []
        for (id, card) in cards {
            let scale = 14 / max(card.frame.width, card.frame.height)
            let width = card.frame.width * scale, height = card.frame.height * scale
            let target = CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
            let proxy: NSPanel
            if let traveling = previous.removeValue(forKey: id) {
                // Retarget the in-flight panel instead of starting a second
                // animation all the way back at the menu bar.
                proxy = traveling
            } else {
                guard let body = card.contentView else { continue }
                body.layoutSubtreeIfNeeded()
                guard let bitmap = body.bitmapImageRepForCachingDisplay(in: body.bounds) else { continue }
                body.cacheDisplay(in: body.bounds, to: bitmap)
                let image = NSImage(size: body.bounds.size)
                image.addRepresentation(bitmap)
                proxy = NSPanel(contentRect: hidden ? card.frame : target,
                                styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
                proxy.isOpaque = false
                proxy.isReleasedWhenClosed = false
                proxy.animationBehavior = .none
                proxy.backgroundColor = .clear
                proxy.level = .statusBar
                proxy.ignoresMouseEvents = true
                proxy.hidesOnDeactivate = false
                let view = NSImageView(frame: NSRect(origin: .zero, size: proxy.frame.size))
                view.imageScaling = .scaleProportionallyUpOrDown
                view.image = image
                proxy.contentView = view
                proxy.alphaValue = hidden ? 1 : 0
                proxy.orderFrontRegardless()
            }
            destinations.append((proxy, proxy.frame, hidden ? target : card.frame, proxy.alphaValue))
            flights[id] = proxy
            if !hidden { card.alphaValue = 0 }
        }
        for flight in previous.values { flight.orderOut(nil) }
        if hidden { refresh() }
        guard !destinations.isEmpty else { return }
        let display = status?.button?.window?.screen ?? destinations.first?.panel.screen ?? NSScreen.main
        menuTransition.run(on: display, duration: 0.27) { [weak self] progress in
            guard let self else { return }
            let t = hidden ? progress * progress * (2 - progress) : PaperTravel.progress(progress)
            for path in destinations {
                func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * t }
                let a = path.from, b = path.to
                path.panel.setFrame(CGRect(x: mix(a.minX, b.minX), y: mix(a.minY, b.minY),
                                           width: mix(a.width, b.width), height: mix(a.height, b.height)),
                                    display: false)
                path.panel.alphaValue = mix(path.opacity, hidden ? 0 : 1)
            }
            if progress == 1 {
                for panel in self.cards.values { panel.alphaValue = 1 }
                for flight in self.flights.values { flight.orderOut(nil) }
                self.flights.removeAll()
            }
        }
    }

    func refreshReminder() {
        let pending = workspace.reminderCards ? workspace.board.remindersDue(at: workspace.now) : []
        if !pending.isEmpty && (workspace.waitingForPreview || workspace.reminderPreview != nil) {
            workspace.cancelReminderPreview()
            return
        }
        guard let first = pending.first ?? workspace.reminderPreview else {
            if reminderPanel.isVisible { reminderPanel.orderOut(nil) }
            presentedReminder = nil
            reminderCount = 0
            return
        }
        guard presentedReminder != first || pending.count != reminderCount || !reminderPanel.isVisible else { return }
        reminderCount = pending.count
        presentedReminder = first
        let screen = status?.button?.window?.screen ?? NSScreen.main
        let rect = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1024, height: 760)
        reminderPanel.level = .popUpMenu
        reminderPanel.showContent(ReminderCard(workspace: workspace, note: first, count: pending.count, preview: pending.isEmpty),
                                  top: CGPoint(x: rect.maxX - 374, y: rect.maxY - 16))
        reminderPanel.orderFrontRegardless()
    }

    func voiceChanged() {
        updateStatus()
        if guideWindow == nil && workspace.voice.phase == .ready && workspace.voice.message != nil {
            showHub()
        }
    }

    func freePoint(for note: Note? = nil, stacked: Bool = false, replacingExamples: Bool = false) -> CGPoint {
        guard let screen = NSScreen.screens.first(where: { $0.visibleFrame.contains(NSEvent.mouseLocation) })
                ?? NSScreen.main else { return .zero }
        var size = CGSize(width: DesktopCard.width, height: stacked ? 345 : 260)
        if let note {
            let preview = NSHostingView(rootView: DesktopCard(workspace: workspace, note: note, others: []))
            size.height = max(140, ceil(preview.fittingSize.height))
        }
        // Reserve the space of cards temporarily hidden by focus. Replaying
        // the tutorial can reuse its own space, never that of a mixed stack.
        var occupied = workspace.board.visible.compactMap { item -> CGRect? in
            if replacingExamples && workspace.board.members(of: item).allSatisfy({
                $0.example != nil && workspace.board.drafts[$0.id.uuidString] == nil
            }) { return nil }
            if workspace.focusID == nil, let frame = cards[item.id]?.frame { return frame }
            let peers = workspace.board.members(of: item).filter { $0.id != item.id }
            let preview = NSHostingView(rootView: DesktopCard(workspace: workspace, note: item, others: peers))
            return Placement.frame(top: item.position, size: PaperScale.size(preview.fittingSize, at: workspace.paperSize.scale),
                                   screens: NSScreen.screens.map(\.visibleFrame), preferAnchor: true)
        }
        if let guideWindow, !replacingExamples { occupied.append(guideWindow.frame) }
        return Placement.freePoint(size: PaperScale.size(size, at: workspace.paperSize.scale),
                                   screen: screen.visibleFrame, occupied: occupied)
    }

    func spreadPositions(_ pages: [Note]) -> [CGPoint] {
        guard let first = pages.first, let host = cards[first.id],
              let screen = host.screen ?? NSScreen.main else { return [] }
        let sizes = pages.map { page in
            let preview = NSHostingView(rootView: DesktopCard(workspace: workspace, note: page, others: []))
            return PaperScale.size(preview.fittingSize, at: workspace.paperSize.scale)
        }
        let occupied = cards.values.filter { $0 !== host }.map(\.frame)
        return Placement.spread(top: host.top, sizes: sizes, screen: screen.visibleFrame, occupied: occupied)
    }

    private func anchor(width: CGFloat) -> CGPoint {
        if let origin = status?.button?.window?.frame, !origin.isEmpty,
           NSScreen.screens.contains(where: { $0.frame.intersects(origin) }) {
            return CGPoint(x: origin.midX - width / 2, y: origin.minY - 7)
        }
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0,y: 0,width: 1200,height: 800)
        return CGPoint(x: screen.midX - width/2, y: screen.maxY - 60)
    }

    func showHub(activate: Bool = true) {
        dismissToast()
        if workspace.notificationNotice != nil {
            workspace.alerts?.reconcile(board: workspace.board, ask: false)
        }
        let width: CGFloat = workspace.page == .compose ? 442 : 396
        hub.showContent(Hub(workspace: workspace), top: anchor(width: width))
        if activate && !workspace.testing {
            hub.makeKeyAndOrderFront(nil)
        } else {
            hub.orderFrontRegardless()
        }
    }

    func closeHub() {
        hub.orderOut(nil)
    }

    func peek(_ id: UUID) {
        previewTimeout?.cancel()
        clearPreview()
        guard let panel = cards[id] else { return }
        previewID = id
        panel.level = .floating
        panel.orderFrontRegardless()
        previewTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(7))
            if !Task.isCancelled { self?.clearPreview() }
        }
    }

    private func clearPreview() {
        let previous = previewID
        previewID = nil
        if let previous, let item = workspace.board.note(previous) { cards[previous]?.level = level(for: item) }
    }

    func toast(_ text: String, action: String, completed: Bool = false,
               view: (() -> Void)? = nil, perform: @escaping () -> Void) {
        dismissToast()
        let panel = Panel(L("Votely 操作反馈"))
        panel.level = .popUpMenu
        let message = Surface(radius: 12) { [weak self] in
            HStack(spacing: 12) {
                if completed {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Ink.done)
                        .font(.system(size: 16)).accessibilityHidden(true)
                }
                Text(text).font(.system(size: 13, weight: .medium)).lineLimit(1)
                if let view {
                    Button(L("查看")) { [weak self] in self?.dismissToast(); view() }
                        .buttonStyle(.plain).foregroundStyle(Ink.muted)
                }
                Button(action) { [weak self] in self?.dismissToast(); perform() }.buttonStyle(KeyStyle(compact: true))
            }.padding(.leading, 15).padding(.trailing, 9).padding(.vertical, 9)
        }
        panel.showContent(message, top: anchor(width: 250))
        let a = hub.isVisible ? CGPoint(x: hub.frame.minX, y: hub.frame.minY - 8) : anchor(width: panel.frame.width)
        panel.measure(at: a)
        panel.orderFrontRegardless()
        toastPanel = panel
        toastTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { self?.dismissToast() }
        }
    }

    private func dismissToast() {
        toastTimeout?.cancel()
        toastPanel?.orderOut(nil)
        toastPanel = nil
    }

    func armPickup(_ id: UUID, at point: CGPoint) -> Bool {
        guard workspace.draggingID == nil, workspace.focusID == nil, workspace.inlineEditor == nil,
              workspace.paperSize.resizingID == nil, !workspace.desktopHidden,
              workspace.board.note(id)?.hasOwnLevel == false, let panel = cards[id], panel.isVisible,
              workspace.board.visible.contains(where: { $0.id != id && !$0.hasOwnLevel && cards[$0.id] != nil })
        else { return false }
        beginDrag(id)
        workspace.pickup = PaperPickup(source: id, start: point, home: panel.frame)
        return true
    }

    private func beginDrag(_ id: UUID) {
        guard workspace.draggingID == nil, let card = cards[id] else { return }
        workspace.draggingID = id
        motion.interrupt(card)
        card.inTransit = true
        card.level = .floating
        card.orderFrontRegardless()
    }

    private func dropTarget(_ id: UUID, location: CGPoint) -> UUID? {
        guard workspace.board.note(id)?.hasOwnLevel == false, workspace.focusID == nil else { return nil }
        let eligible = workspace.board.visible.filter { note in
            note.id != id && !note.hasOwnLevel && workspace.pickup?.collected.contains(note.id) != true &&
                workspace.inlineEditor?.draft.target != note.id &&
                cards[note.id]?.frame.insetBy(dx: 18, dy: 12).contains(location) == true
        }
        guard eligible.count > 1 else { return eligible.first?.id }
        // Overlapping cards should select the one the user can actually see.
        let windows = NSApp.orderedWindows
        return eligible.min {
            let a = cards[$0.id].flatMap { windows.firstIndex(of: $0) } ?? Int.max
            let b = cards[$1.id].flatMap { windows.firstIndex(of: $0) } ?? Int.max
            return a < b
        }?.id
    }

    func drag(_ id: UUID, at point: CGPoint, shook: Bool) {
        beginDrag(id)
        guard workspace.draggingID == id, !shookLoose, !gatherOnRelease else { return }
        if shook, workspace.focusID == nil, workspace.pickup?.collected.isEmpty != false {
            hoverTimer?.cancel()
            hovered = nil
            workspace.stackTarget = nil
            if workspace.board.looseSheets(for: id).count > 1 {
                workspace.pickup = nil
                // The mouse-up still needs its original NSView.
                gatherOnRelease = true
                return
            } else if let item = workspace.board.note(id), workspace.board.members(of: item).count > 1 {
                workspace.pickup = nil
                shookLoose = workspace.spread(id)
                return
            }
        }
        if let pickup = workspace.pickup {
            let returning = pickup.nearStart(point) && !pickup.collected.isEmpty
            if pickup.returning != returning { workspace.pickup?.returning = returning }
        }
        let candidate = workspace.pickup?.nearStart(point) == true ? nil : dropTarget(id, location: point)
        guard candidate != hovered else { return }
        hovered = candidate
        workspace.stackTarget = nil
        hoverTimer?.cancel()
        guard let candidate else { return }
        let collecting = workspace.pickup?.source == id
        if collecting { workspace.stackTarget = candidate }
        hoverTimer = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(collecting ? 380 : 460)) } catch { return }
            guard let self, self.hovered == candidate, self.workspace.draggingID == id,
                  self.cards[candidate]?.isVisible == true else { return }
            if collecting {
                guard self.workspace.pickup?.source == id else { return }
                self.workspace.pickup?.collected.append(candidate)
                self.workspace.stackTarget = nil
                self.hovered = nil
            } else {
                self.workspace.stackTarget = candidate
            }
        }
    }

    private func clearDrag(_ id: UUID) {
        hoverTimer?.cancel()
        hoverTimer = nil
        hovered = nil
        workspace.stackTarget = nil
        workspace.pickup = nil
        workspace.draggingID = nil
        shookLoose = false
        gatherOnRelease = false
        cards[id]?.inTransit = false
        if let item = workspace.board.note(id) { cards[id]?.level = level(for: item) }
    }

    func cancelDrag(_ id: UUID) {
        guard workspace.draggingID == id else { return }
        let settle = workspace.pickup != nil && !workspace.desktopHidden && !reduceMotion && !motion.active
        clearDrag(id)
        guard let card = cards[id], let top = card.requestedTop else { return }
        let from = card.top
        card.resize(card.frame.size, at: top)
        if settle && from != card.top {
            motion.play(.gather(front: id, sheets: [id]), from: [id: from], cards: cards, retiring: [:])
        }
    }

    func drop(_ id: UUID, at point: CGPoint) {
        guard workspace.draggingID == id else { return }
        let pickup = workspace.pickup
        let target = workspace.stackTarget.flatMap { dropTarget(id, location: point) == $0 ? $0 : nil }
        let gather = gatherOnRelease
        let spread = shookLoose
        if pickup?.nearStart(point) == true { cancelDrag(id); return }
        clearDrag(id)
        guard let card = cards[id] else { return }
        if gather {
            workspace.gather(id)
        } else if let pickup, !pickup.collected.isEmpty || target != nil {
            let targets = pickup.collected + [target].compactMap { $0 }
            let landing = targets.last.flatMap { cards[$0] }
            let top = landing.flatMap { $0.frame.contains(point) ? $0.top : nil } ?? card.top
            workspace.collect(id, targets: targets, at: top)
        } else if !spread, let target {
            workspace.stack(id, onto: target)
        } else {
            card.resize(card.frame.size, at: card.top)
            workspace.move(id, to: card.top)
        }
    }
}
