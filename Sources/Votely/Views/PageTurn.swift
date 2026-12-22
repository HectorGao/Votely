import SwiftUI
import VotelyCore

/// Both faces are live SwiftUI content. The old sheet lifts around its edge
/// while the newly exposed one settles into the front of the stack.
struct PageTurn {
    let from: Note
    let direction: StackDirection
    static let duration = 0.34
    private let started = ProcessInfo.processInfo.systemUptime
    var elapsed: TimeInterval { ProcessInfo.processInfo.systemUptime - started }

    struct Pose {
        let rise: Double
        let tilt: Double
        let entering: Double
        let edgeShift: Double
    }

    func pose(_ elapsed: TimeInterval) -> Pose {
        let t = min(1, max(0, elapsed / Self.duration))
        let lift = t * t * (3 - 2 * t)
        let lifted = direction == .next ? lift : 1 - lift
        // The 50-point previews travel a much shorter distance. Settle
        // their small completion controls before the full sheet lands.
        let edge = min(1, max(0, elapsed / 0.135))
        return Pose(rise: lift, tilt: -42 * lifted, entering: 38 * pow(1 - lifted, 2),
                    edgeShift: 1 - edge * edge * (3 - 2 * edge))
    }
}

struct TurnTimeline<Content: View>: View {
    let turn: PageTurn
    @ViewBuilder let content: (PageTurn.Pose?) -> Content
    @ViewState private var finished = false

    var body: some View {
        // Measure from the wheel event, including layout time. Keep the
        // same view hierarchy when resting so a button press isn't lost.
        TimelineView(.animation(minimumInterval: 1 / 90, paused: finished)) { _ in
            let elapsed = turn.elapsed
            content(finished || elapsed >= PageTurn.duration ? nil : turn.pose(elapsed))
        }
        .task {
            try? await Task.sleep(for: .seconds(max(0, PageTurn.duration - turn.elapsed)))
            if !Task.isCancelled { finished = true }
        }
    }
}

struct TurningPage<Front: View, Back: View>: View {
    let turn: PageTurn
    let pose: PageTurn.Pose
    let incoming: Front
    let outgoing: Back

    // Reversing a turn lays the previous page back down from the top. Use
    // the same hinge for both directions so the motion can be retraced.
    var body: some View {
        Group {
            if turn.direction == .next {
                incoming.offset(y: pose.entering).overlay {
                    lifted(outgoing, fraction: 1 - pose.rise)
                }
            } else {
                incoming.hidden().overlay(alignment: .top) {
                    outgoing.fixedSize().offset(y: pose.entering)
                }.overlay {
                    lifted(incoming, fraction: pose.rise)
                }
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func lifted(_ sheet: some View, fraction: Double) -> some View {
        GeometryReader { frame in
            sheet
                .fixedSize()
                .frame(width: frame.size.width, height: frame.size.height * fraction, alignment: .bottom)
                .clipped()
                .compositingGroup()
                .shadow(color: .black.opacity(0.22), radius: 7, y: 4)
                .rotation3DEffect(.degrees(pose.tilt), axis: (1, 0, 0), anchor: .bottom, perspective: 0.22)
        }
    }
}
