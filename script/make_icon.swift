import AppKit

// Draw the mark at every optical size. Coordinates use a 1024-unit square.
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func draw(size: Int, name: String) throws {
    let pixels = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    let graphics = NSGraphicsContext(bitmapImageRep: pixels)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = graphics
    let context = graphics.cgContext
    context.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    func shape(_ box: CGRect, _ radius: Double, _ color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: box, xRadius: radius, yRadius: radius).fill()
    }
    let ink = NSColor(srgbRed: 0.115, green: 0.13, blue: 0.121, alpha: 1)
    let orange = NSColor(srgbRed: 0.89, green: 0.31, blue: 0.1, alpha: 1)
    let plate = CGRect(x: 102, y: 102, width: 820, height: 820)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -12), blur: 27, color: NSColor.black.withAlphaComponent(0.23).cgColor)
    shape(plate, 184, NSColor(white: 0.78, alpha: 1))
    context.restoreGState()
    let face = NSBezierPath(roundedRect: plate.insetBy(dx: 3, dy: 3).offsetBy(dx: 0, dy: 5), xRadius: 182, yRadius: 182)
    NSGradient(starting: NSColor(srgbRed: 1, green: 0.998, blue: 0.98, alpha: 1),
               ending: NSColor(srgbRed: 0.9, green: 0.89, blue: 0.85, alpha: 1))!.draw(in: face, angle: -90)
    let heights: [CGFloat] = [126, 260, 472, 322, 165, 292, 120]
    for (i,h) in heights.enumerated() {
        let w: CGFloat = size < 64 ? 56 : 51
        let x = 512 + CGFloat(i - 3) * 86 - w / 2
        shape(CGRect(x: x, y: 512 - h/2, width: w, height: h), w / 2, i == 2 ? orange : ink)
    }
    NSGraphicsContext.restoreGraphicsState()
    try pixels.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
}

for size in [16, 32, 128, 256, 512] {
    try draw(size: size, name: "icon_\(size)x\(size).png")
    try draw(size: size * 2, name: "icon_\(size)x\(size)@2x.png")
}
