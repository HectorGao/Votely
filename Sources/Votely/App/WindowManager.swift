import AppKit
import SwiftUI
import VotelyCore

@MainActor
final class WindowManager {
    let workspace: Workspace
    let hub = Panel("Votely", editable: true)
    private(set) var cards: [UUID: Panel] = [:]
    private var status: NSStatusItem?
    private var toastPanel: Panel?
    private var toastTimeout: Task<Void,Never>?
    private var previewTimeout: Task<Void,Never>?
    private var previewID: UUID?
    private var hoverTimer: Task<Void,Never>?
    private var hovered: UUID?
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
        item.button?.toolTip = "Votely · 便签"
        item.button?.setAccessibilityLabel("Votely 便签")
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        status = item
        updateStatus()
    }

    func updateStatus() {
        let symbol: String
        if workspace.voice.phase == .listening { symbol = "mic.fill" }
        else if workspace.focusID != nil { symbol = "moon.fill" }
        else if workspace.board.active.contains(where: { $0.section(at: workspace.now) == .attention }) {
            symbol = "waveform.badge.exclamationmark"
        } else { symbol = "waveform" }
        let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: "Votely")
            ?? NSImage(systemSymbolName: "waveform", accessibilityDescription: "Votely")
        icon?.isTemplate = true
        status?.button?.image = icon
    }

    var statusInstalled: Bool { status?.button?.image != nil }

    func styleChanged() {
        switch workspace.appearance {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }

    func refresh(turn: StackDirection? = nil) {
        let items = workspace.desktop
        let ids = Set(items.map(\.id))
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
                card = Panel("Votely 便签")
            }
            let peers = workspace.focusID == nil ? workspace.board.members(of: item).filter { $0.id != item.id } : []
            card.stackKey = item.groupKey
            card.turnPage = nil
            if !peers.isEmpty {
                card.turnPage = { [weak workspace, id = item.id] direction in
                    guard let workspace, workspace.draggingID == nil else { return }
                    workspace.cycle(id, direction: direction)
                }
            }
            let motion: PageTurn?
            if let turn, let previous, let old = peers.first(where: { $0.id == previous }),
               !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                motion = PageTurn(from: old, direction: turn)
            } else { motion = nil }
            let content = DesktopCard(workspace: workspace, note: item, others: peers, motion: motion)
            // A drag has a transient frame until the user releases the mouse.
            if item.id != workspace.draggingID {
                card.showContent(content, top: item.position)
            }
            card.level = item.isFloating || item.id == previewID ? .floating : Self.desktop
            if !card.isVisible { card.orderFrontRegardless() }
            cards[item.id] = card
        }
        for panel in retiring.values { panel.orderOut(nil) }
        updateStatus()
    }

    func voiceChanged() {
        updateStatus()
        if workspace.voice.phase == .ready && workspace.voice.message != nil {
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
        let occupied = workspace.board.visible.compactMap { item -> CGRect? in
            if replacingExamples && workspace.board.members(of: item).allSatisfy({
                $0.example != nil && workspace.board.drafts[$0.id.uuidString] == nil
            }) { return nil }
            if workspace.focusID == nil, let frame = cards[item.id]?.frame { return frame }
            let peers = workspace.board.members(of: item).filter { $0.id != item.id }
            let preview = NSHostingView(rootView: DesktopCard(workspace: workspace, note: item, others: peers))
            return Placement.frame(top: item.position, size: preview.fittingSize, screens: NSScreen.screens.map(\.visibleFrame))
        }
        return Placement.freePoint(size: size, screen: screen.visibleFrame, occupied: occupied)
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
        if let previewID, workspace.board.note(previewID)?.isFloating != true {
            cards[previewID]?.level = Self.desktop
        }
        previewID = nil
    }

    func toast(_ text: String, action: String, completed: Bool = false,
               view: (() -> Void)? = nil, perform: @escaping () -> Void) {
        dismissToast()
        let panel = Panel("Votely 操作反馈")
        panel.level = .popUpMenu
        let message = Surface(radius: 12) { [weak self] in
            HStack(spacing: 12) {
                if completed {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Ink.done)
                        .font(.system(size: 16)).accessibilityHidden(true)
                }
                Text(text).font(.system(size: 13, weight: .medium)).lineLimit(1)
                if let view {
                    Button("查看") { [weak self] in self?.dismissToast(); view() }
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

    private func dropTarget(_ id: UUID, location: CGPoint) -> UUID? {
        guard workspace.board.note(id)?.isFloating == false else { return nil }
        return workspace.board.visible.first { note in
            note.id != id && !note.isFloating &&
                cards[note.id]?.frame.insetBy(dx: 20, dy: 14).contains(location) == true
        }?.id
    }

    func drag(_ id: UUID, at point: CGPoint) {
        if workspace.draggingID == nil {
            workspace.draggingID = id
            cards[id]?.level = .floating
            cards[id]?.orderFrontRegardless()
        }
        let candidate = dropTarget(id, location: point)
        guard candidate != hovered else { return }
        hovered = candidate
        workspace.stackTarget = nil
        hoverTimer?.cancel()
        guard let candidate else { return }
        hoverTimer = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(460))
            guard !Task.isCancelled, self?.hovered == candidate else { return }
            self?.workspace.stackTarget = candidate
        }
    }

    func drop(_ id: UUID, at point: CGPoint) {
        hoverTimer?.cancel()
        let target = workspace.stackTarget
        workspace.stackTarget = nil
        hovered = nil
        workspace.draggingID = nil
        guard let card = cards[id] else { return }
        card.level = workspace.board.note(id)?.isFloating == true ? .floating : Self.desktop
        if let target, dropTarget(id, location: point) == target {
            workspace.stack(id, onto: target)
        } else {
            card.resize(card.frame.size, at: card.top)
            workspace.move(id, to: card.top)
        }
    }
}
