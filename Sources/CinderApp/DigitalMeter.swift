import SwiftUI
import CinderCore

struct DigitalMeter: View {
    @Environment(\.cinderTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    private var fill: Color { theme.map { Color(hex: $0.colors["meter.fill"]!) } ?? .ember(for: scheme) }
    @ObservedObject var display: PlaybackDisplay
    let needle: Bool
    private func normalized(_ db: Double) -> Double { (max(-90, min(0, db)) + 90) / 90 }
    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            channel("Peak", db: display.snapshot.peakDB)
            channel("RMS", db: display.snapshot.rmsDB)
        }.padding(.horizontal, theme == nil ? 0 : 10).padding(.vertical, theme == nil ? 0 : 6)
            .background(theme.map { Color(hex: $0.colors["meter.background"]!) } ?? .clear, in: RoundedRectangle(cornerRadius: 12))
            .foregroundStyle(theme.map { Color(hex: $0.colors["meter.text"]!) } ?? .primary)
    }
    private func channel(_ label: String, db: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text(label); Spacer(); Text(db.isFinite ? String(format: "%.1f dBFS", db) : "−∞ dBFS").monospacedDigit() }
            if needle {
                Canvas { context, size in
                    let center = CGPoint(x: size.width / 2, y: size.height - 5)
                    let radius = min(size.width / 2 - 16, size.height - 14)
                    var arc = Path()
                    arc.addArc(center: center, radius: radius, startAngle: .degrees(210), endAngle: .degrees(330), clockwise: false)
                    context.stroke(arc, with: .color(theme.map { Color(hex: $0.colors["meter.track"]!) } ?? .secondary.opacity(0.3)), lineWidth: 2)
                    let angle = (210 + normalized(db) * 120) * .pi / 180
                    var hand = Path(); hand.move(to: center)
                    hand.addLine(to: CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle)))
                    context.stroke(hand, with: .color(fill), lineWidth: 2)
                }.frame(height: 42)
            } else {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(theme.map { Color(hex: $0.colors["meter.track"]!) } ?? .secondary.opacity(0.2))
                        Capsule().fill(fill).frame(width: geometry.size.width * normalized(db))
                    }
                }.frame(height: 8)
            }
            HStack { Text("−90"); Spacer(); Text("−45"); Spacer(); Text("0 dBFS") }
                .font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
        }.frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
    }
}
