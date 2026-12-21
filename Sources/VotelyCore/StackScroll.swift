import Foundation

public enum StackDirection: Sendable { case previous, next }

/// A wheel sends discrete ticks. A trackpad sends many small deltas, then
/// inertial events which can outlive the window content that started them.
public struct StackScroll: Sendable {
    public enum Phase: Sendable { case began, changed, ended, unphased }
    private var distance: Double = 0
    private var didTurn = false
    private var lastEvent = -Double.infinity

    public init() {}

    public mutating func turn(x: Double, y: Double, precise: Bool, phase: Phase,
                              momentum: Bool, timestamp: TimeInterval) -> StackDirection? {
        guard !momentum else { return nil }
        let newGesture = phase == .began || (phase == .unphased && timestamp - lastEvent > 0.20)
        lastEvent = timestamp
        if newGesture || phase == .ended {
            distance = 0
            didTurn = false
        }
        guard phase != .ended, abs(y) > abs(x) else { return nil }
        if !precise && phase == .unphased { return y < 0 ? .next : .previous }
        guard !didTurn else { return nil }
        distance += y
        guard abs(distance) >= (precise ? 18 : 1) else { return nil }
        didTurn = true
        return distance < 0 ? .next : .previous
    }
}
