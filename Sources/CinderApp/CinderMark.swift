import SwiftUI
import CinderCore

/// Keep the in-app mark aligned with the bundled flame and three signal bars.
struct CinderMark: View {
    @Environment(\.cinderTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if theme == nil && scheme == .light {
            Canvas { context, size in
                let side = min(size.width, size.height)
                context.scaleBy(x: side / 1024, y: side / 1024)
                let tile = Path(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                                cornerRadius: 210, style: .continuous)
                let blue = Color.playbackAccent(nil, .light)
                context.fill(tile, with: .linearGradient(Gradient(colors: [Color(hex: "#2989EA"), blue, Color(hex: "#003986")]),
                                                         startPoint: CGPoint(x: 400, y: 100), endPoint: CGPoint(x: 624, y: 924)))
                var flame = Path()
                flame.move(to: CGPoint(x: 512, y: 846))
                flame.addCurve(to: CGPoint(x: 341, y: 335), control1: CGPoint(x: 214, y: 846), control2: CGPoint(x: 128, y: 509))
                flame.addQuadCurve(to: CGPoint(x: 390, y: 458), control: CGPoint(x: 348, y: 414))
                flame.addCurve(to: CGPoint(x: 480, y: 172), control1: CGPoint(x: 472, y: 364), control2: CGPoint(x: 493, y: 266))
                flame.addQuadCurve(to: CGPoint(x: 686, y: 455), control: CGPoint(x: 665, y: 260))
                flame.addQuadCurve(to: CGPoint(x: 750, y: 381), control: CGPoint(x: 730, y: 433))
                flame.addCurve(to: CGPoint(x: 512, y: 846), control1: CGPoint(x: 884, y: 596), control2: CGPoint(x: 765, y: 846))
                flame.closeSubpath()
                for (x, y, height) in [(345, 530, 155), (470, 416, 313), (595, 505, 196)] {
                    flame.addRoundedRect(in: CGRect(x: x, y: y, width: 84, height: height),
                                         cornerSize: CGSize(width: 42, height: 42))
                }
                context.fill(flame, with: .color(.white), style: FillStyle(eoFill: true))
            }
        } else {
            Image(nsImage: NSApplication.shared.applicationIconImage).resizable()
        }
    }
}
