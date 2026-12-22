import AppKit

/// Shared by the menu extra, the in-app signature and the .icns generator.
/// Draw in a sixteen-unit, top-left grid, with optical adjustments at menu size.
enum VotelySymbol {
    enum State: String, CaseIterable {
        case ready, recording, attention, hidden, focus, update

        var description: String {
            switch self {
            case .ready: "Votely 便签"
            case .recording: "Votely 正在口述"
            case .attention: "Votely 有待处理的便签"
            case .hidden: "Votely 桌面便签已收起"
            case .focus: "Votely 正在专注"
            case .update: "Votely 有新版本"
            }
        }
    }

    static func draw(in context: CGContext, rect: CGRect, ink: CGColor, signal: CGColor? = nil,
                     state: State = .ready, small: Bool = false) {
        let c = context
        c.saveGState()
        defer { c.restoreGState() }
        c.translateBy(x: rect.minX, y: rect.minY)
        c.scaleBy(x: rect.width / 16, y: rect.height / 16)
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        c.setFillColor(ink)
        c.setStrokeColor(ink)
        c.setLineCap(.round)
        c.setLineJoin(.round)

        // A curled square of paper. Round the lip and the lifted tip separately.
        c.move(to: CGPoint(x: 4.8, y: 0))
        c.addLine(to: CGPoint(x: 11.2, y: 0))
        c.addCurve(to: CGPoint(x: 16, y: 4.8),
                   control1: CGPoint(x: 14.59, y: 0), control2: CGPoint(x: 16, y: 1.41))
        c.addLine(to: CGPoint(x: 16, y: 9.46))
        c.addQuadCurve(to: CGPoint(x: 15.13, y: 10.33), control: CGPoint(x: 16, y: 10.33))
        c.addLine(to: CGPoint(x: 13.84, y: 10.33))
        c.addCurve(to: CGPoint(x: 10.33, y: 13.84),
                   control1: CGPoint(x: 11.41, y: 10.33), control2: CGPoint(x: 10.33, y: 11.41))
        c.addLine(to: CGPoint(x: 10.33, y: 15.13))
        c.addQuadCurve(to: CGPoint(x: 9.46, y: 16), control: CGPoint(x: 10.33, y: 16))
        c.addLine(to: CGPoint(x: 4.8, y: 16))
        c.addCurve(to: CGPoint(x: 0, y: 11.2),
                   control1: CGPoint(x: 1.41, y: 16), control2: CGPoint(x: 0, y: 14.59))
        c.addLine(to: CGPoint(x: 0, y: 4.8))
        c.addCurve(to: CGPoint(x: 4.8, y: 0),
                   control1: CGPoint(x: 0, y: 1.41), control2: CGPoint(x: 1.41, y: 0))
        c.closePath()
        c.fillPath()
        let inset: CGFloat = small ? 11.49 : 11.19
        c.move(to: CGPoint(x: inset, y: 14.9))
        c.addLine(to: CGPoint(x: inset, y: 13.91))
        c.addQuadCurve(to: CGPoint(x: 13.91, y: inset), control: CGPoint(x: inset, y: inset))
        c.addLine(to: CGPoint(x: 14.9, y: inset))
        c.addCurve(to: CGPoint(x: 15.18, y: 12.06),
                   control1: CGPoint(x: 15.47, y: inset), control2: CGPoint(x: 15.62, y: 11.62))
        c.addLine(to: CGPoint(x: 12.06, y: 15.18))
        c.addCurve(to: CGPoint(x: inset, y: 14.9),
                   control1: CGPoint(x: 11.62, y: 15.62), control2: CGPoint(x: inset, y: 15.47))
        c.fillPath()

        // Sampled from the spoken name "Votely" (local synthesis). Separate
        // syllables sit either side of the recording cursor. Preserve the
        // unequal attack and decay instead of mirroring a single peak.
        let samples: [(CGFloat, CGFloat)] = small
            ? [(0.46, 0.56), (2.83, 3.12), (1.54, 1.36), (4.62, 4.89), (1.26, 1.37), (1.97, 2.16), (0.24, 0.29)]
            : [(0.16, 0.27), (0.25, 0.44), (1.94, 2.49), (2.99, 3.22), (3.16, 3.16),
               (3.22, 2.6), (2.6, 2.38), (1.41, 1.29), (4.67, 4.86), (1.1, 1.25),
               (2.13, 2.38), (2.44, 2.28), (2.33, 2.82), (2.13, 2.28), (1.75, 1.49),
               (1.18, 1.07), (0.51, 0.54), (0.18, 0.16), (0.04, 0.05)]
        let cursor = small ? 3 : 8
        let x0: CGFloat = small ? 7.49 : 7.17
        for (i, sample) in samples.enumerated() {
            let key = i == cursor
            let x = x0 + CGFloat(i - cursor) * (small ? 1.85 : 0.655)
            c.setBlendMode(key && signal != nil ? .normal : .clear)
            c.setStrokeColor(key ? signal ?? ink : ink)
            c.setLineWidth(small ? (key ? 1.42 : 1.07) : (key ? 0.56 : 0.42))
            c.move(to: CGPoint(x: x, y: 7.22 - sample.0))
            c.addLine(to: CGPoint(x: x, y: 7.22 + sample.1))
            c.strokePath()
        }

        if state != .ready {
            c.setBlendMode(.clear)
            c.fillEllipse(in: CGRect(x: 11.6, y: -3, width: 7.5, height: 7.5))
            c.setBlendMode(.normal)
            c.setStrokeColor(ink)
            c.setFillColor(ink)
            c.setLineWidth(1.5)
            func line(_ x: CGFloat, _ y: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
                c.move(to: CGPoint(x: x, y: y))
                c.addLine(to: CGPoint(x: x2, y: y2))
                c.strokePath()
            }
            switch state {
            case .ready: break
            case .attention:
                c.setLineWidth(1.14)
                c.strokeEllipse(in: CGRect(x: 13.34, y: -0.81, width: 3.62, height: 3.62))
            case .hidden:
                line(13.3, 1, 17, 1)
            case .recording:
                c.fillEllipse(in: CGRect(x: 12.9, y: -1.25, width: 4.5, height: 4.5))
            case .focus:
                c.fillEllipse(in: CGRect(x: 12.6, y: -1.5, width: 5, height: 5))
                c.setBlendMode(.clear)
                c.fillEllipse(in: CGRect(x: 14.55, y: -2, width: 4.3, height: 4.3))
            case .update:
                c.setLineWidth(1.35)
                line(15.15, -1.2, 15.15, 2.65)
                line(13.25, 0.78, 15.15, 2.65)
                line(17.05, 0.78, 15.15, 2.65)
            }
        }
        c.endTransparencyLayer()
    }

    static func menuImage(_ state: State) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            let rect = state == .ready ? CGRect(x: 1, y: 1, width: 16, height: 16)
                                       : CGRect(x: 0, y: 2, width: 16, height: 16)
            draw(in: c, rect: rect, ink: NSColor.black.cgColor, state: state, small: true)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = state.description
        return image
    }
}
