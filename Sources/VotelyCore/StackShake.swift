import Foundation

/// Observe only a drag that began on a paper handle. Count full strokes
/// between extrema in screen points, independent of event coalescing.
public struct StackShake: Sendable {
    private struct Axis: Sendable {
        var extreme: CGFloat
        var lastTime: TimeInterval
        var sign: CGFloat = 0
        var strokes: [TimeInterval] = []

        mutating func sample(_ value: CGFloat, at time: TimeInterval) -> Bool {
            let delta = value - extreme
            if delta * sign > 0 {
                extreme = value
                lastTime = time
                return false
            }
            guard abs(delta) >= 28 else { return false }
            if time - lastTime > 0.25 { strokes.removeAll(keepingCapacity: true) }
            strokes.removeAll { time - $0 > 0.60 }
            strokes.append(time)
            extreme = value
            lastTime = time
            sign = delta > 0 ? 1 : -1
            return strokes.count >= 4
        }
    }

    private var x: Axis
    private var y: Axis
    public private(set) var triggered = false

    public init(start: CGPoint, at time: TimeInterval) {
        x = Axis(extreme: start.x, lastTime: time)
        y = Axis(extreme: start.y, lastTime: time)
    }

    public mutating func sample(_ point: CGPoint, at time: TimeInterval) -> Bool {
        guard !triggered else { return false }
        triggered = x.sample(point.x, at: time) || y.sample(point.y, at: time)
        return triggered
    }
}
