import AppKit
import SwiftUI

extension View {
    /// A desktop note is a non-activating panel. Track even while another app
    /// has keyboard focus, without inserting an interactive view above controls.
    func hoverHelp(_ text: String) -> some View {
        background(HelpRegion(text: text).allowsHitTesting(false))
            .accessibilityHint(Text(verbatim: text))
    }
}

private struct HelpRegion: NSViewRepresentable {
    var text: String
    func makeNSView(context: Context) -> HelpAnchor { HelpAnchor() }
    func updateNSView(_ view: HelpAnchor, context: Context) { view.caption = text }
    static func dismantleNSView(_ view: HelpAnchor, coordinator: ()) { HoverHelp.shared.leave(view) }
}

@MainActor final class HelpAnchor: NSView {
    var caption = "" {
        didSet { if oldValue != caption { HoverHelp.shared.leave(self) } }
    }
    private var region: NSTrackingArea?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let region { removeTrackingArea(region) }
        // Hosting views can report the entire unclipped sheet as visibleRect.
        // Constrain the tracking area to this control, even inside a stack.
        region = nil
        let rect = visibleRect.intersection(bounds)
        guard !rect.isEmpty else { return }
        let next = NSTrackingArea(rect: rect, options: [.activeAlways, .mouseEnteredAndExited],
                                  owner: self, userInfo: nil)
        addTrackingArea(next)
        region = next
    }

    override func mouseEntered(with event: NSEvent) { HoverHelp.shared.enter(self) }
    override func mouseExited(with event: NSEvent) { HoverHelp.shared.leave(self) }
    override func viewWillMove(toWindow window: NSWindow?) {
        if window !== self.window { HoverHelp.shared.leave(self) }
        super.viewWillMove(toWindow: window)
    }
}

@MainActor final class HoverHelp {
    static let shared = HoverHelp()
    private weak var anchor: HelpAnchor?
    private var task: Task<Void, Never>?
    private var monitor: Any?
    private(set) var panel: NSPanel?

    func enter(_ view: HelpAnchor) {
        cancel()
        guard !view.caption.isEmpty, NSEvent.pressedMouseButtons == 0 else { return }
        anchor = view
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown,
            .otherMouseDown, .keyDown, .scrollWheel]) { [weak self] event in
            self?.cancel()
            return event
        }
        task = Task { [weak view] in
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            defer { if !Task.isCancelled { self.cancel() } }
            guard let view, self.isUnderPointer(view) else { return }
            self.show(view)
            for _ in 0..<32 {
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled, self.isUnderPointer(view) else { return }
            }
        }
    }

    private func isUnderPointer(_ view: HelpAnchor) -> Bool {
        guard anchor === view, let host = view.window, host.isVisible, host.alphaValue > 0,
              !view.isHiddenOrHasHiddenAncestor, NSEvent.pressedMouseButtons == 0 else { return false }
        let mouse = NSEvent.mouseLocation
        let local = view.convert(host.convertPoint(fromScreen: mouse), from: nil)
        return view.bounds.contains(local) && view.visibleRect.contains(local) &&
            NSWindow.windowNumber(at: mouse, belowWindowWithWindowNumber: 0) == host.windowNumber
    }

    private func show(_ view: HelpAnchor) {
        guard let screen = view.window?.screen else { return }
        let content = NSHostingView(rootView:
            Text(verbatim: view.caption).font(.system(size: 12)).foregroundStyle(Ink.text)
                .lineLimit(3).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 248, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Ink.paper, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Ink.rule, lineWidth: 0.7)))
        content.sizingOptions = [.intrinsicContentSize]
        let size = content.intrinsicContentSize
        let bounds = screen.visibleFrame.insetBy(dx: 5, dy: 5)
        let p = NSEvent.mouseLocation
        let x = min(max(p.x - 10, bounds.minX), bounds.maxX - size.width)
        let below = p.y - 18 - size.height
        let y = below >= bounds.minY ? below : min(p.y + 16, bounds.maxY - size.height)
        let frame = NSRect(origin: NSPoint(x: x, y: y), size: size)
        let bubble = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        bubble.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        bubble.ignoresMouseEvents = true
        bubble.isOpaque = false
        bubble.backgroundColor = .clear
        bubble.isReleasedWhenClosed = false
        bubble.hasShadow = true
        bubble.hidesOnDeactivate = false
        bubble.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        bubble.title = view.caption
        bubble.contentView = content
        bubble.setFrame(frame, display: true)
        bubble.orderFrontRegardless()
        panel = bubble
    }

    func leave(_ view: HelpAnchor) {
        if anchor === view { cancel() }
    }

    func cancel() {
        anchor = nil
        task?.cancel()
        task = nil
        panel?.orderOut(nil)
        panel = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
