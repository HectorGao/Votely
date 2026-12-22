import SwiftUI

/// A critically damped curve normalized to land exactly at the boundary.
struct PaperTravel {
    let start: TimeInterval
    let from: CGFloat
    let to: CGFloat
    var duration = 0.28

    static func progress(_ t: Double) -> Double {
        let x = max(0, min(t, 1)) * 7.2
        return (1 - (1 + x) * exp(-x)) / (1 - 8.2 * exp(-7.2))
    }

    func height(at now: TimeInterval) -> CGFloat {
        round(from + (to - from) * Self.progress((now - start) / duration))
    }
}

/// The hosting panel needs a real size on every frame. A plain animated
/// SwiftUI frame reports only its target size to AppKit, which makes the
/// window jump. Keep the content at its natural size and move the paper edge.
struct FoldingPaper<Content: View>: View {
    let reduceMotion: Bool
    @ViewBuilder let content: () -> Content
    @ViewState private var target: CGFloat?
    @ViewState private var fold: PaperTravel?

    var body: some View {
        Surface(radius: 14) {
            TimelineView(.animation(paused: fold == nil)) { _ in
                let height = fold?.height(at: ProcessInfo.processInfo.systemUptime) ?? target
                content()
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { value in
                        guard value > 0, target != value else { return }
                        let now = ProcessInfo.processInfo.systemUptime
                        if let original = fold?.height(at: now) ?? target, !reduceMotion {
                            fold = PaperTravel(start: now, from: original, to: value)
                        } else { fold = nil }
                        target = value
                    }
                    .frame(height: height, alignment: .top)
                    .clipped()
            }
        }
        .task(id: fold?.start) {
            guard let fold else { return }
            do { try await Task.sleep(for: .seconds(fold.duration)) } catch { return }
            if self.fold?.start == fold.start { self.fold = nil }
        }
    }
}

/// Only fade in the newly revealed controls. A cross-fade between whole
/// sheets doubles every line of text, including the stationary title.
struct RevealedControls: ViewModifier {
    let reduceMotion: Bool
    @ViewState private var visible = false

    func body(content: Content) -> some View {
        content
            .opacity(visible || reduceMotion ? 1 : 0)
            .offset(y: visible || reduceMotion ? 0 : -5)
            .onAppear {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { visible = true }
            }
    }
}
