import AppKit
import SwiftUI
import VotelyCore

@MainActor
private final class ContentView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var needsPanelToBecomeKey: Bool { (window as? Panel)?.editable == true }
}

/// Keep the hosting view alive while a clock opens, changes or closes. A
/// page turn installs a new face, but never replaces the NSPanel itself.
@MainActor @Observable
final class PaperFace {
    var note: Note
    var others: [Note]
    let motion: PageTurn?

    init(note: Note, others: [Note], motion: PageTurn?) {
        self.note = note
        self.others = others
        self.motion = motion
    }
}

private struct PaperHost: View {
    let workspace: Workspace
    let face: PaperFace

    var body: some View {
        let sizing = workspace.paperSize
        let scale = sizing.scale
        let others = face.others + workspace.pickupPages(for: face.note.id)
        let picked = workspace.pickup?.collected.contains(face.note.id) == true
        PaperSizeLayout(scale: scale) {
            DesktopCard(workspace: workspace, note: face.note, others: others, motion: face.motion)
                .scaleEffect(scale, anchor: .topLeading)
        }
        .overlay(alignment: .bottomTrailing) {
            ResizeCorner(workspace: workspace, noteID: face.note.id)
                .frame(width: 18, height: 18)
                .padding(.trailing, CGFloat(min(3, others.count)) * 6 * scale + 2)
                .padding(.bottom, 2)
        }
        .overlay {
            if sizing.resizingID == face.note.id {
                Text(L("全部便签  %ld%%", sizing.percent)).font(.system(size: 12, weight: .medium))
                    .monospacedDigit().padding(.horizontal, 12).padding(.vertical, 7)
                    .foregroundStyle(Ink.paper).background(Capsule().fill(Ink.text))
                    .allowsHitTesting(false).transition(.opacity)
            }
        }
        .animation(workspace.reduceMotion ? nil : .easeOut(duration: 0.12), value: sizing.resizingID)
        .opacity(picked ? 0.22 : 1)
        .animation(workspace.reduceMotion ? nil : .easeOut(duration: 0.16), value: picked)
    }
}

@MainActor
final class Panel: NSPanel {
    var editable: Bool
    var escape: (() -> Void)?
    var commit: (() -> Void)?
    var lostFocus: (() -> Void)?
    var shortcut: ((Shortcuts.Key, Bool) -> Void)?
    var turnPage: ((StackDirection) -> Void)?
    var stackKey: UUID? {
        didSet { if stackKey != oldValue { scroll = StackScroll() } }
    }
    private var scroll = StackScroll()
    private var contentGeneration = 0
    private var face: PaperFace?
    private var paperTop: CGPoint?
    var requestedTop: CGPoint? { paperTop }
    var inTransit = false
    private var holdingVoice = false
    override var canBecomeKey: Bool { editable }
    override var canBecomeMain: Bool { false }
    override var acceptsFirstResponder: Bool { editable }

    init(_ title: String, editable: Bool = false) {
        self.editable = editable
        let mask: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]
        super.init(contentRect: CGRect(x: 0, y: 0, width: 350, height: 180), styleMask: mask,
                   backing: .buffered, defer: false)
        self.title = title
        isReleasedWhenClosed = false
        isRestorable = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        isMovableByWindowBackground = editable
        becomesKeyOnlyIfNeeded = false
        collectionBehavior = editable
            ? [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
            : [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    func showPaper(_ note: Note, others: [Note], motion: PageTurn?, workspace: Workspace) {
        paperTop = note.position
        if let face, face.note.id == note.id, motion == nil {
            if face.note != note { face.note = note }
            if face.others != others { face.others = others }
            if !inTransit { resize(frame.size, at: note.position) }
            return
        }
        let page = PaperFace(note: note, others: others, motion: motion)
        face = page
        showContent(PaperHost(workspace: workspace, face: page), top: note.position)
    }

    func showContent<Body: View>(_ view: Body, top: CGPoint) {
        contentGeneration += 1
        let generation = contentGeneration
        let wrapped = view.fixedSize().onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] size in
            Task { @MainActor [weak self] in
                guard let self, self.isVisible, generation == self.contentGeneration else { return }
                self.resize(size, at: self.inTransit ? self.top : self.paperTop ?? self.top)
            }
        }
        // During a fold the host can receive the next layout a frame
        // before the window resizes. Keep the live paper pinned to the top.
        let host = ContentView(rootView: wrapped.frame(minHeight: 0, maxHeight: .infinity, alignment: .top))
        host.sizingOptions = [.intrinsicContentSize]
        contentView = host
        resize(host.intrinsicContentSize, at: top)
    }

    func measure(at point: CGPoint? = nil) {
        if let contentView { resize(contentView.intrinsicContentSize, at: point ?? top) }
    }

    var top: CGPoint { CGPoint(x: frame.minX, y: frame.maxY) }

    func resize(_ size: CGSize, at point: CGPoint) {
        guard size.width.isFinite, size.height.isFinite, size.width > 30, size.height > 20 else { return }
        let rounded = CGSize(width: ceil(size.width), height: ceil(size.height))
        let rect = Placement.frame(top: point, size: rounded, screens: NSScreen.screens.map(\.visibleFrame),
                                   preferAnchor: paperTop == point)
        guard frame != rect else { return }
        setFrame(rect, display: true)
        invalidateShadow()
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard editable else { return false }
        if event.type == .keyUp, holdingVoice, event.keyCode == Shortcuts.Key.voice.code {
            releaseVoice()
            return true
        }
        guard event.type == .keyDown else { return false }
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let composing = (firstResponder as? NSTextView)?.hasMarkedText() == true
        // Some text input paths deliver these chords directly to a key
        // panel instead of passing them through the global hot-key service.
        if !composing, flags == [.control, .option],
           let key = Shortcuts.Key.allCases.first(where: { $0.code == event.keyCode }),
           let shortcut {
            if !event.isARepeat {
                if key == .voice { holdingVoice = true }
                shortcut(key, true)
            }
            return true
        }
        if !composing, flags == .command, [36, 76].contains(event.keyCode), let commit {
            commit()
            return true
        }
        if !composing, flags.isEmpty, event.keyCode == 53, let escape {
            escape()
            return true
        }
        return false
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handleKey(event) || super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, let turnPage,
           event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
            let phase: StackScroll.Phase
            if !event.phase.intersection([.ended, .cancelled]).isEmpty { phase = .ended }
            else if event.phase.contains(.began) { phase = .began }
            else { phase = event.phase.isEmpty ? .unphased : .changed }
            if let direction = scroll.turn(x: event.scrollingDeltaX, y: event.scrollingDeltaY,
                                           precise: event.hasPreciseScrollingDeltas, phase: phase,
                                           momentum: !event.momentumPhase.isEmpty, timestamp: event.timestamp) {
                turnPage(direction)
            }
            return
        }
        if !handleKey(event) { super.sendEvent(event) }
    }

    override func cancelOperation(_ sender: Any?) { escape?() }
    private func releaseVoice() {
        guard holdingVoice else { return }
        holdingVoice = false
        shortcut?(.voice, false)
    }
    override func resignKey() {
        super.resignKey()
        releaseVoice()
        lostFocus?()
    }
}

struct DragRegion: NSViewRepresentable {
    let workspace: Workspace
    let noteID: UUID
    var editsOnDoubleClick = false
    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ view: Handle, context: Context) {
        view.workspace = workspace
        view.id = noteID
        view.editsOnDoubleClick = editsOnDoubleClick
    }

    final class Handle: NSView {
        weak var workspace: Workspace?
        var id: UUID?
        var editsOnDoubleClick = false
        private var offset: CGPoint?
        private var origin = CGPoint.zero
        private var moved = false
        private var caught = false
        private var shake: StackShake?
        private var hold: Task<Void, Never>?
        private let lift = DisplayTransition()
        private var closedHand = false

        private func grab() {
            if !closedHand { NSCursor.closedHand.push(); closedHand = true }
        }

        private func release() {
            lift.stop()
            hold?.cancel()
            hold = nil
            if closedHand { NSCursor.pop(); closedHand = false }
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil {
                release()
                if offset != nil, let id { workspace?.windows?.cancelDrag(id) }
                offset = nil
            }
            super.viewWillMove(toWindow: newWindow)
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() {
            if !editsOnDoubleClick { addCursorRect(bounds, cursor: .openHand) }
        }
        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            release()
            let point = window.convertPoint(toScreen: event.locationInWindow)
            caught = false
            if let panel = window as? Panel, panel.inTransit {
                workspace?.windows?.motion.interrupt(panel)
                caught = true
            }
            origin = point
            offset = CGPoint(x: point.x - window.frame.minX, y: window.frame.maxY - point.y)
            shake = StackShake(start: point, at: event.timestamp)
            moved = false
            guard event.clickCount == 1, let id else { return }
            hold = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(420)) } catch { return }
                guard let self, !self.moved, let base = self.offset,
                      self.workspace?.windows?.armPickup(id, at: point) == true else { return }
                self.grab()
                guard self.workspace?.reduceMotion == false, let panel = self.window as? Panel else { return }
                // Lift by just five points. A drag interrupts the lift at
                // the current offset, leaving the grip directly in hand.
                self.lift.run(on: panel.screen, duration: 0.16) { [weak self, weak panel] t in
                    guard let self, let panel, self.workspace?.pickup?.source == id else { return }
                    let dy = (5 * PaperTravel.progress(t)).rounded()
                    self.offset = CGPoint(x: base.x, y: base.y + dy)
                    panel.setFrameTopLeftPoint(CGPoint(x: point.x - base.x, y: point.y + base.y + dy))
                }
            }
        }
        override func mouseDragged(with event: NSEvent) {
            guard let window, let offset, let id else { return }
            let point = window.convertPoint(toScreen: event.locationInWindow)
            if !moved {
                guard hypot(point.x - origin.x, point.y - origin.y) >= 3 else { return }
                moved = true
                lift.stop()
                hold?.cancel()
                grab()
            }
            window.setFrameTopLeftPoint(CGPoint(x: point.x - offset.x, y: point.y + offset.y))
            workspace?.windows?.drag(id, at: point, shook: shake?.sample(point, at: event.timestamp) == true)
        }
        override func mouseUp(with event: NSEvent) {
            guard offset != nil else { return }
            offset = nil
            shake = nil
            release()
            if moved {
                moved = false
                if let id, let window {
                    workspace?.windows?.drop(id, at: window.convertPoint(toScreen: event.locationInWindow))
                }
            } else if let id {
                if workspace?.pickup?.source == id {
                    workspace?.windows?.cancelDrag(id)
                    return
                }
                if caught, let panel = window as? Panel { workspace?.move(id, to: panel.top) }
                if editsOnDoubleClick, event.clickCount == 2 { workspace?.editInPlace(id) }
            }
        }
    }
}
