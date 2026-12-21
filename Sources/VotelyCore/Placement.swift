import CoreGraphics
import Foundation

/// Window positions use the top left corner in AppKit screen coordinates.
public enum Placement {
    public static func frame(top: CGPoint, size: CGSize, screens: [CGRect]) -> CGRect {
        let desired = CGRect(x: top.x, y: top.y - size.height, width: size.width, height: size.height)
        guard let first = screens.first else { return desired }
        let screen = screens.reduce(first) { best, screen in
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

    private static func area(_ rect: CGRect) -> CGFloat {
        rect.isNull ? 0 : rect.width * rect.height
    }
}
