import AppKit
import QuartzCore

/// A change of stack membership, separate from a wheel turn.
enum PaperMove {
    case spread(front: UUID, sheets: [UUID])
    case gather(front: UUID, sheets: [UUID])
}

/// Move the actual panels at the refresh rate of the display. No snapshots
/// change size, so type remains crisp and a moving sheet is still draggable.
@MainActor
final class PaperMotion {
    private struct Path {
        let panel: Panel
        let start: CGPoint
        let end: CGPoint
        let delay: TimeInterval
        let retiring: Bool
        let duration: TimeInterval
    }

    private var paths: [Path] = []
    private let animator = DisplayTransition()
    var active: Bool { !paths.isEmpty }
    func isGathering(_ panel: Panel) -> Bool {
        paths.contains { $0.panel === panel && $0.retiring }
    }

    func interrupt(_ panel: Panel) {
        paths.removeAll { $0.panel === panel }
        panel.inTransit = false
        if paths.isEmpty { stop() }
    }

    func stop() {
        animator.stop()
        for path in paths {
            if path.retiring { path.panel.orderOut(nil) }
            path.panel.inTransit = false
            path.panel.alphaValue = 1
            path.panel.ignoresMouseEvents = false
        }
        paths.removeAll()
    }

    func play(_ move: PaperMove, from previous: [UUID: CGPoint], cards: [UUID: Panel],
              retiring: [UUID: Panel]) {
        switch move {
        case let .spread(front, sheets):
            guard let anchor = previous[front], let host = cards[front] else { break }
            for (index, id) in sheets.dropFirst().enumerated() {
                guard let panel = cards[id] else { continue }
                let end = panel.top
                // The top edge of a revealed preview is directly under the
                // hand. Its siblings fan out with a slight phase difference.
                let from = CGPoint(x: anchor.x, y: anchor.y - CGFloat(min(index + 1, 3)) * 8)
                paths.append(Path(panel: panel, start: previous[id] ?? from, end: end,
                                  delay: Double(min(index, 3)) * 0.018, retiring: false, duration: 0.37))
            }
            host.orderFrontRegardless()
        case let .gather(front, sheets):
            guard let host = cards[front] else { break }
            let end = host.top
            for id in sheets {
                guard let panel = id == front ? host : retiring[id], let from = previous[id] else { continue }
                let leaving = id != front
                if !leaving && from == end { continue }
                paths.append(Path(panel: panel, start: from, end: end,
                                  delay: leaving ? 0 : min(Double(sheets.count - 1) * 0.012, 0.04),
                                  retiring: leaving, duration: leaving ? 0.30 : 0.32))
            }
            host.orderFrontRegardless()
        }
        guard let screen = paths.first?.panel.screen ?? NSScreen.main, !paths.isEmpty else { stop(); return }
        for path in paths {
            path.panel.inTransit = true
            path.panel.ignoresMouseEvents = path.retiring
            path.panel.setFrameTopLeftPoint(path.start)
        }
        let duration = paths.map { $0.delay + $0.duration }.max() ?? 0
        animator.run(on: screen, duration: duration) { [weak self] progress in
            self?.step(progress * duration)
            if progress == 1 { self?.finish() }
        }
    }

    private func step(_ elapsed: Double) {
        for path in paths {
            let t = max(0, min(1, (elapsed - path.delay) / path.duration))
            // Critically damped travel, normalized to land precisely. No
            // bounce across the display edge or past a prospective drop.
            let k = PaperTravel.progress(t)
            let point = CGPoint(x: path.start.x + k * (path.end.x - path.start.x),
                                y: path.start.y + k * (path.end.y - path.start.y))
            path.panel.setFrameTopLeftPoint(point)
            if path.retiring {
                let fade = max(0, (t - 0.46) / 0.54)
                path.panel.alphaValue = 1 - fade * fade * (3 - 2 * fade)
            }
        }
    }

    func finish() {
        for path in paths where !path.retiring {
            let panel = path.panel
            panel.resize(panel.frame.size, at: panel.requestedTop ?? path.end)
        }
        stop()
    }
}


/// A short, interruptible change driven by the local display. NSWindow's
/// implicit animator can finish early or keep traveling after a reversal.
@MainActor
final class DisplayTransition: NSObject {
    private var link: CADisplayLink?
    private var safety: Task<Void, Never>?
    private var frame: ((Double) -> Void)?
    private var start: CFTimeInterval = 0
    private var duration: Double = 0

    func stop() {
        link?.invalidate()
        link = nil
        safety?.cancel()
        safety = nil
        frame = nil
    }

    func run(on screen: NSScreen?, duration: Double, _ frame: @escaping (Double) -> Void) {
        stop()
        guard let screen, duration > 0 else { frame(1); return }
        self.frame = frame
        self.duration = duration
        start = CACurrentMediaTime()
        link = screen.displayLink(target: self, selector: #selector(step))
        link?.add(to: .main, forMode: .common)
        // Unplugging the monitor or putting it to sleep can stop callbacks.
        safety = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(duration + 0.16)) } catch { return }
            self?.finish()
        }
    }

    @objc private func step(_ sender: CADisplayLink) {
        let progress = (CACurrentMediaTime() - start) / duration
        if progress >= 1 { finish() } else { frame?(progress) }
    }

    private func finish() {
        let last = frame
        stop()
        last?(1)
    }
}
