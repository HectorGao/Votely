import CoreGraphics
import Foundation

/// Window positions use the top left corner in AppKit screen coordinates.
public enum Placement {
    public static func frame(top: CGPoint, size: CGSize, screens: [CGRect], preferAnchor: Bool = false) -> CGRect {
        let desired = CGRect(x: top.x, y: top.y - size.height, width: size.width, height: size.height)
        guard let first = screens.first else { return desired }
        // A saved top-left belongs to its display even if expanding the
        // sheet would put most of the new area on an adjacent screen.
        // During a drag use the actual intersection until the paper lands.
        let anchored = preferAnchor ? screens.first(where: {
            top.x >= $0.minX && top.x < $0.maxX && top.y > $0.minY && top.y <= $0.maxY
        }) : nil
        let screen = anchored ?? screens.reduce(first) { best, screen in
            area(screen.intersection(desired)) > area(best.intersection(desired)) ? screen : best
        }
        return CGRect(x: max(screen.minX, min(desired.minX, screen.maxX - size.width)),
                      y: max(screen.minY, min(desired.minY, screen.maxY - size.height)),
                      width: size.width, height: size.height)
    }

    public static func freePoint(size: CGSize, screen: CGRect, occupied: [CGRect]) -> CGPoint {
        let box = screen.insetBy(dx: 20, dy: 20)
        // Look just past the edges of existing notes before tolerating any overlap.
        let xs = [box.minX] + occupied.map { $0.maxX + 14 }.sorted()
        let ys = [box.maxY] + occupied.map { $0.minY - 14 }.sorted(by: >)
        for x in xs where x >= box.minX && x + size.width <= box.maxX {
            for y in ys where y <= box.maxY && y - size.height >= box.minY {
                let frame = CGRect(x: x, y: y - size.height, width: size.width, height: size.height)
                if !occupied.contains(where: { $0.intersects(frame) }) { return CGPoint(x: x, y: y) }
            }
        }
        let step = CGFloat(occupied.count % 8) * 24
        return CGPoint(x: box.minX + step, y: box.maxY - step)
    }

    /// Keep the paper in hand in place. Look for a nearby row or column
    /// before cascading; a crowded desktop should still expose the grips.
    public static func spread(top: CGPoint, sizes: [CGSize], screen: CGRect, occupied: [CGRect]) -> [CGPoint] {
        let gap: CGFloat = 14
        var taken = occupied.filter { screen.intersects($0) }
        var result: [CGPoint] = []
        for size in sizes {
            func bounded(_ x: CGFloat, _ y: CGFloat) -> CGRect {
                frame(top: CGPoint(x: x, y: y), size: size, screens: [screen])
            }
            var best = bounded(top.x, top.y)
            if let first = result.first {
                var cost = CGFloat.infinity
                func consider(_ x: CGFloat, _ y: CGFloat) {
                    let box = bounded(x, y)
                    let dx = abs(box.minX - first.x), dy = abs(box.maxY - first.y)
                    // Prefer a horizontal fan, then the row below the hand.
                    var score = hypot(dx, dy * 1.85) + (box.maxY > first.y ? 8 : 0)
                    guard score < cost else { return }
                    for other in taken {
                        let overlap = box.intersection(other.insetBy(dx: -gap, dy: -gap))
                        if !overlap.isNull {
                            score += area(overlap)
                            if abs(other.maxY - box.maxY) < 36 && overlap.width > 100 { score += 1_000_000 }
                        }
                        if score >= cost { return }
                    }
                    cost = score
                    best = box
                }
                for box in taken.reversed() {
                    consider(box.maxX + gap, box.maxY)
                    consider(box.minX - size.width - gap, box.maxY)
                    consider(box.minX, box.minY - gap)
                    consider(box.minX, box.maxY + size.height + gap)
                    consider(box.minX, box.maxY - 40)
                    consider(box.minX, box.maxY + 40)
                }
                for x in [screen.minX, screen.maxX - size.width] {
                    consider(x, screen.maxY)
                    consider(x, screen.minY + size.height)
                }
            }
            result.append(CGPoint(x: best.minX, y: best.maxY))
            taken.append(best)
        }
        return result
    }

    private static func area(_ rect: CGRect) -> CGFloat {
        rect.isNull ? 0 : rect.width * rect.height
    }
}
