import AppKit
import SwiftUI
import VotelyCore

@MainActor @Observable
final class PaperSizing {
    private static let key = "desktopPaperScale"
    private let defaults: UserDefaults?
    private(set) var scale: CGFloat
    var percent: Int { Int((scale * 100).rounded()) }
    private(set) var resizingID: UUID?
    private let easing = DisplayTransition()
    #if DEBUG
    var testVisibleHeight: CGFloat?
    #endif

    func displayHeight(at point: CGPoint) -> CGFloat {
        #if DEBUG
        if let testVisibleHeight { return testVisibleHeight }
        #endif
        return (NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main)?.visibleFrame.height ?? 720
    }

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        scale = PaperScale.bounded(defaults?.double(forKey: Self.key) ?? 1)
    }

    func begin(_ id: UUID) {
        easing.stop()
        resizingID = id
    }

    func set(_ value: CGFloat) {
        easing.stop()
        scale = PaperScale.bounded(value)
        if resizingID == nil { defaults?.set(scale, forKey: Self.key) }
    }

    func finish() {
        resizingID = nil
        set(CGFloat(percent) / 100)
    }

    func reset(reduceMotion: Bool) {
        easing.stop()
        resizingID = nil
        defaults?.set(1.0, forKey: Self.key)
        guard !reduceMotion, scale != 1 else { scale = 1; return }
        let initial = scale
        easing.run(on: NSScreen.main, duration: 0.23) { [weak self] progress in
            self?.scale = initial + (1 - initial) * PaperTravel.progress(progress)
        }
    }
}

/// A scale effect alone leaves both the window bounds and its drop region
/// at 100%. Give the hosting panel the same footprint as the scaled paper.
struct PaperSizeLayout: Layout {
    let scale: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        PaperScale.size(subviews[0].sizeThatFits(.unspecified), at: scale)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: .unspecified)
    }
}

/// The grab area keeps its physical size even on the smallest sheet.
struct ResizeCorner: NSViewRepresentable {
    let workspace: Workspace
    let noteID: UUID

    func makeNSView(context: Context) -> Corner {
        let view = Corner()
        view.toolTip = "拖动调整全部便签大小，双击恢复 100%"
        view.setAccessibilityLabel("调整全部便签大小")
        return view
    }

    func updateNSView(_ view: Corner, context: Context) {
        view.workspace = workspace
        view.noteID = noteID
    }

    final class Corner: NSView {
        weak var workspace: Workspace?
        var noteID: UUID?
        private var original: (point: CGPoint, size: CGSize, scale: CGFloat)?
        private var area: NSTrackingArea?
        private var hover = false { didSet { needsDisplay = true } }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .frameResize(position: .bottomRight, directions: .all))
        }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let area { removeTrackingArea(area) }
            let tracking = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                          owner: self, userInfo: nil)
            addTrackingArea(tracking)
            area = tracking
        }
        override func mouseEntered(with event: NSEvent) { hover = true }
        override func mouseExited(with event: NSEvent) { hover = false }
        override func draw(_ dirtyRect: NSRect) {
            NSColor.labelColor.withAlphaComponent(hover || original != nil ? 0.7 : 0.28).setStroke()
            let path = NSBezierPath()
            path.lineWidth = 1.2
            path.lineCapStyle = .round
            for d: CGFloat in [4, 8] {
                path.move(to: CGPoint(x: bounds.maxX - 5 - d, y: 5))
                path.line(to: CGPoint(x: bounds.maxX - 5, y: 5 + d))
            }
            path.stroke()
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            guard let panel = window as? Panel, !panel.inTransit, let workspace, let noteID,
                  workspace.draggingID == nil else { return }
            if event.clickCount == 2 {
                workspace.paperSize.reset(reduceMotion: workspace.reduceMotion)
                return
            }
            original = (panel.convertPoint(toScreen: event.locationInWindow), panel.frame.size, workspace.paperSize.scale)
            workspace.paperSize.begin(noteID)
            needsDisplay = true
        }
        override func mouseDragged(with event: NSEvent) {
            guard let window, let original else { return }
            let point = window.convertPoint(toScreen: event.locationInWindow)
            workspace?.paperSize.set(PaperScale.dragged(from: original.scale, size: original.size,
                dx: point.x - original.point.x, dy: point.y - original.point.y))
        }
        override func mouseUp(with event: NSEvent) {
            if original != nil { mouseDragged(with: event); finish() }
        }
        private func finish() {
            guard original != nil else { return }
            original = nil
            workspace?.paperSize.finish()
            needsDisplay = true
        }
        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil { finish() }
            super.viewWillMove(toWindow: newWindow)
        }
    }
}
