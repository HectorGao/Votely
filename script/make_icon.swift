import AppKit

@main
struct IconMaker {
    static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for size in [16, 32, 128, 256, 512] {
            try draw(size: size, name: "icon_\(size)x\(size).png", folder: folder)
            try draw(size: size * 2, name: "icon_\(size)x\(size)@2x.png", folder: folder)
        }
    }

    static func draw(size: Int, name: String, folder: URL) throws {
        let pixels = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        let graphics = NSGraphicsContext(bitmapImageRep: pixels)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        let context = graphics.cgContext
        context.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
        let ink = NSColor(srgbRed: 0.128, green: 0.142, blue: 0.132, alpha: 1)
        let orange = NSColor(srgbRed: 1, green: 0.362, blue: 0.113, alpha: 1)
        let plate = CGRect(x: 102, y: 102, width: 820, height: 820)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -12), blur: 27, color: NSColor.black.withAlphaComponent(0.23).cgColor)
        NSColor(srgbRed: 0.70, green: 0.70, blue: 0.66, alpha: 1).setFill()
        NSBezierPath(roundedRect: plate, xRadius: 184, yRadius: 184).fill()
        context.restoreGState()
        let face = NSBezierPath(roundedRect: plate.insetBy(dx: 3, dy: 4).offsetBy(dx: 0, dy: 4), xRadius: 182, yRadius: 182)
        NSGradient(starting: NSColor(srgbRed: 1, green: 0.998, blue: 0.98, alpha: 1),
                   ending: NSColor(srgbRed: 0.906, green: 0.9, blue: 0.855, alpha: 1))!.draw(in: face, angle: -90)
        NSColor.white.withAlphaComponent(0.64).setStroke()
        face.lineWidth = 3
        face.stroke()
        context.translateBy(x: 0, y: 1024)
        context.scaleBy(x: 1, y: -1)
        let inset: CGFloat = size < 64 ? 192 : 222
        let mark = CGRect(x: inset + 5, y: inset, width: 1024 - 2 * inset, height: 1024 - 2 * inset)
        context.setShadow(offset: CGSize(width: 0, height: -4), blur: 2,
                          color: NSColor.white.withAlphaComponent(0.9).cgColor)
        VotelySymbol.draw(in: context, rect: mark, ink: ink.cgColor, signal: orange.cgColor, small: size < 64)
        NSGraphicsContext.restoreGraphicsState()
        try pixels.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
