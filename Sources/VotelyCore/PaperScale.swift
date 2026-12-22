import Foundation

/// A single desktop magnification. Measure from the mouse-down frame so
/// changing the panel's size under the cursor never compounds the change.
public enum PaperScale {
    public static let range: ClosedRange<CGFloat> = 0.8...1.5

    public static func bounded(_ scale: CGFloat) -> CGFloat {
        guard scale.isFinite, scale > 0 else { return 1 }
        return min(range.upperBound, max(range.lowerBound, scale))
    }

    public static func size(_ size: CGSize, at scale: CGFloat) -> CGSize {
        let scale = bounded(scale)
        return CGSize(width: ceil(size.width * scale), height: ceil(size.height * scale))
    }

    public static func dragged(from scale: CGFloat, size: CGSize, dx: CGFloat, dy: CGFloat) -> CGFloat {
        guard size.width > 0, size.height > 0, dx.isFinite, dy.isFinite else { return bounded(scale) }
        // Project the pointer onto the corner's diagonal. A horizontal drag
        // grows the paper just as a downward drag does (AppKit's y points up).
        let drag = (dx * size.width - dy * size.height) / (size.width * size.width + size.height * size.height)
        let value = max(range.lowerBound, bounded(scale) * (1 + drag))
        return abs(value - 1) < 0.012 ? 1 : bounded(value)
    }
}
