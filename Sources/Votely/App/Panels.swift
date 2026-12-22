import AppKit
import SwiftUI
import VotelyCore

@MainActor
private final class ContentView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var needsPanelToBecomeKey: Bool { (window as? Panel)?.editable == true }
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

    func showContent<Body: View>(_ view: Body, top: CGPoint) {
        contentGeneration += 1
        let generation = contentGeneration
        let wrapped = view.fixedSize().onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] size in
            Task { @MainActor [weak self] in
                guard let self, self.isVisible, generation == self.contentGeneration else { return }
                self.resize(size, at: self.top)
            }
        }
        let host = ContentView(rootView: wrapped)
        host.sizingOptions = [.intrinsicContentSize]
        contentView = host
        resize(host.fittingSize, at: top)
    }

    func measure(at point: CGPoint? = nil) {
        if let contentView { resize(contentView.fittingSize, at: point ?? top) }
    }

    var top: CGPoint { CGPoint(x: frame.minX, y: frame.maxY) }

    func resize(_ size: CGSize, at point: CGPoint) {
        guard size.width.isFinite, size.height.isFinite, size.width > 30, size.height > 20 else { return }
        let rounded = CGSize(width: ceil(size.width), height: ceil(size.height))
        let rect = Placement.frame(top: point, size: rounded, screens: NSScreen.screens.map(\.visibleFrame))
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
    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ view: Handle, context: Context) {
        view.workspace = workspace
        view.id = noteID
    }

    final class Handle: NSView {
        weak var workspace: Workspace?
        var id: UUID?
        private var offset: CGPoint?
        private var moved = false

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            let point = window.convertPoint(toScreen: event.locationInWindow)
            offset = CGPoint(x: point.x - window.frame.minX, y: point.y - window.frame.minY)
            moved = false
            NSCursor.closedHand.push()
        }
        override func mouseDragged(with event: NSEvent) {
            guard let window, let offset, let id else { return }
            moved = true
            let point = window.convertPoint(toScreen: event.locationInWindow)
            window.setFrameOrigin(CGPoint(x: point.x - offset.x, y: point.y - offset.y))
            workspace?.windows?.drag(id, at: point)
        }
        override func mouseUp(with event: NSEvent) {
            guard offset != nil else { return }
            NSCursor.pop()
            offset = nil
            if moved, let id, let window {
                workspace?.windows?.drop(id, at: window.convertPoint(toScreen: event.locationInWindow))
            }
            moved = false
        }
    }
}
