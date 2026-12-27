import AppKit

/// A transparent, fixed-size mark. Keep its white strokes independent of the app theme.
@MainActor enum MenuBarIcon {
    private static var cached: (symbol: String, ring: MenuBarRing?, image: NSImage)?

    static func image(symbol: String, ring: MenuBarRing?) -> NSImage {
        if let cached, cached.symbol == symbol, cached.ring == ring { return cached.image }
        let image = NSImage(size: NSSize(width: 20, height: 20), flipped: false) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            // Separate the strokes from a light wallpaper without adding a background plate.
            context.setShadow(offset: CGSize(width: 0, height: -0.35), blur: 1.35, color: CGColor(gray: 0, alpha: 0.8))
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.setShadow(offset: .zero, blur: 0.9, color: CGColor(gray: 0, alpha: 1))
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            if let ring {
                drawRing(ring.percent, in: context)
                let inset = bounds.insetBy(dx: 4.75, dy: 4.75)
                drawSymbol(ring.symbol, in: inset.offsetBy(dx: ring.symbol == "play" ? 0.5 : 0, dy: 0))
            } else if symbol == "flame" {
                drawEmber(in: context)
            } else {
                drawSymbol(symbol, in: bounds.insetBy(dx: 0.5, dy: 0.5))
            }
            context.endTransparencyLayer()
            context.endTransparencyLayer()
            context.restoreGState()
            return true
        }
        image.isTemplate = false
        cached = (symbol, ring, image)
        return image
    }

    // Cinder's flame and three audio bars, simplified for the menu bar.
    private nonisolated static func drawEmber(in context: CGContext) {
        context.setStrokeColor(CGColor(gray: 1, alpha: 1))
        context.setLineWidth(1.75)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        context.move(to: CGPoint(x: 9, y: 18.5))
        context.addCurve(to: CGPoint(x: 17, y: 8), control1: CGPoint(x: 14, y: 16), control2: CGPoint(x: 17, y: 12))
        context.addCurve(to: CGPoint(x: 10, y: 1.5), control1: CGPoint(x: 17, y: 4), control2: CGPoint(x: 14, y: 1.5))
        context.addCurve(to: CGPoint(x: 3, y: 8), control1: CGPoint(x: 6, y: 1.5), control2: CGPoint(x: 3, y: 4))
        context.addCurve(to: CGPoint(x: 9, y: 18.5), control1: CGPoint(x: 3, y: 12), control2: CGPoint(x: 10, y: 14))
        context.closePath()
        context.strokePath()
        context.setLineWidth(1.5)
        for (x, height) in [(7, 3), (10, 6), (13, 4)] {
            context.move(to: CGPoint(x: CGFloat(x), y: 5.5))
            context.addLine(to: CGPoint(x: CGFloat(x), y: 5.5 + CGFloat(height)))
        }
        context.strokePath()
    }

    private nonisolated static func drawSymbol(_ symbol: String, in rect: CGRect) {
        let style = NSImage.SymbolConfiguration(pointSize: 18, weight: .medium)
            .applying(.init(paletteColors: [.white]))
        guard let mark = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(style) else { return }
        let scale = rect.width / max(mark.size.width, mark.size.height)
        let width = mark.size.width * scale
        let height = mark.size.height * scale
        mark.draw(in: CGRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height))
    }

    private nonisolated static func drawRing(_ percent: Int, in context: CGContext) {
        context.setLineWidth(2)
        context.setStrokeColor(CGColor(gray: 1, alpha: 0.55))
        context.strokeEllipse(in: CGRect(x: 2, y: 2, width: 16, height: 16))
        guard percent > 0 else { return }
        context.setStrokeColor(CGColor(gray: 1, alpha: 1))
        context.setLineCap(.round)
        context.addArc(center: CGPoint(x: 10, y: 10), radius: 8, startAngle: .pi / 2,
                       endAngle: .pi / 2 - CGFloat(percent) * .pi / 50, clockwise: true)
        context.strokePath()
    }
}
