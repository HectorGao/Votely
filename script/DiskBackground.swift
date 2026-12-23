import AppKit

// Finder supplies localized app and Applications labels. Keep the one
// instruction language-neutral and align it with the icons in make_dmg.sh.
let size = NSSize(width: 540, height: 304)
let image = NSImage(size: size)
for scale in [1, 2] {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 540 * scale,
        pixelsHigh: 304 * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSColor(srgbRed: 248/255, green: 247/255, blue: 242/255, alpha: 1).setFill()
    NSRect(origin: .zero, size: size).fill()
    NSColor(srgbRed: 176/255, green: 68/255, blue: 36/255, alpha: 1).setStroke()
    let path = NSBezierPath()
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    path.lineWidth = 3.2
    let center = size.height - 136
    for (x, h): (CGFloat, CGFloat) in [(238, 2), (245, 12), (252, 26), (259, 8), (266, 16)] {
        path.move(to: NSPoint(x: x, y: center - h/2))
        path.line(to: NSPoint(x: x, y: center + h/2))
    }
    path.move(to: NSPoint(x: 273, y: center))
    path.line(to: NSPoint(x: 302, y: center))
    path.move(to: NSPoint(x: 291, y: center - 11))
    path.line(to: NSPoint(x: 302, y: center))
    path.line(to: NSPoint(x: 291, y: center + 11))
    path.stroke()
    NSGraphicsContext.restoreGraphicsState()
    image.addRepresentation(bitmap)
}
try image.tiffRepresentation!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
