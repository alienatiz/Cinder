import AppKit
import CinderCore

/// A single template image keeps the menu item compact and lets macOS choose its tint.
struct MenuBarRing: Equatable {
    let percent: Int
    let symbol: String

    @MainActor init?(model: AppModel, elapsed: Int) {
        guard model.menuBarDisplay == .ring, !model.checkingOutput, model.armed == nil,
              [.playing, .pausing, .paused].contains(model.state) else { return nil }
        let duration = max(1, Int(model.sessionDurationSeconds))
        percent = min(duration, max(0, elapsed)) * 100 / duration
        let status = model.menuBarStatus(elapsed: elapsed)
        symbol = status.symbol == "waveform" ? "play.fill" : status.symbol
    }

    // Keep only the last template. The label also observes unrelated model changes.
    @MainActor private static var cached: (ring: MenuBarRing, image: NSImage)?
    @MainActor var image: NSImage {
        if let cached = Self.cached, cached.ring == self { return cached.image }
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let track = NSBezierPath(ovalIn: NSRect(x: 1.5, y: 1.5, width: 15, height: 15))
            track.lineWidth = 2
            NSColor.black.withAlphaComponent(0.3).setStroke()
            track.stroke()
            if percent > 0 {
                let arc = NSBezierPath()
                arc.appendArc(withCenter: NSPoint(x: 9, y: 9), radius: 7.5, startAngle: 90,
                              endAngle: 90 - CGFloat(percent) * 3.6, clockwise: true)
                arc.lineWidth = 2
                arc.lineCapStyle = .round
                NSColor.black.setStroke()
                arc.stroke()
            }
            if let mark = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
                let scale = 8 / max(mark.size.width, mark.size.height)
                let size = NSSize(width: mark.size.width * scale, height: mark.size.height * scale)
                let center: CGFloat = symbol == "play.fill" ? 9.5 : 9
                mark.draw(in: NSRect(x: center - size.width / 2, y: 9 - size.height / 2,
                                     width: size.width, height: size.height))
            }
            return true
        }
        image.isTemplate = true
        Self.cached = (self, image)
        return image
    }
}
