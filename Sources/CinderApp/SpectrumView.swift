import SwiftUI
import CinderAudio
import CinderCore

@MainActor final class SpectrumDisplay: ObservableObject {
    @Published var levels: [Float] = []
}

@MainActor struct SpectrumView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var display: SpectrumDisplay
    @Environment(\.cinderTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    init(model: AppModel) {
        self.model = model
        self.display = model.spectrumDisplay
    }

    private var frequencies: ArraySlice<Int> {
        let rate = model.renderSampleRate ?? model.outputRate
        return OutputSpectrum.centers.prefix { rate <= 0 || Double($0) < rate / 2 }
    }

    private var summary: String {
        guard let peak = display.levels.indices.prefix(frequencies.count).max(by: { display.levels[$0] < display.levels[$1] }),
              display.levels[peak] > -90 else { return model.t("No signal") }
        var text = String(format: model.t("Strongest band: %d Hz, %.1f dBFS"), frequencies[peak], Double(display.levels[peak]))
        if model.boost.band != .off {
            text += ", " + model.boost.band.frequency + " +\(model.boost.db) dB"
        }
        return text
    }

    var body: some View {
        let fill = theme.map { Color(hex: $0.colors["meter.fill"]!) } ?? .ember(for: scheme)
        let ink = theme.map { Color(hex: $0.colors["meter.text"]!) } ?? .primary
        let marker = Int(model.boost.band.rawValue)
        let centers = frequencies
        let values = display.levels
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .trailing, spacing: 0) {
                Text("0 dBFS")
                Spacer()
                Text("−90")
            }.frame(height: 54)
            Canvas { context, size in
                let height = size.height - 19
                let width = size.width / CGFloat(centers.count)
                for i in [0, 1, 2, 3] {
                    let y = height * CGFloat(i) / 3
                    let guide = CGRect(x: 0, y: y, width: size.width, height: 1)
                    context.fill(Path(guide), with: .color(ink.opacity(contrast == .increased ? 0.35 : 0.13)))
                }
                for (i, hz) in centers.enumerated() {
                    let x = (CGFloat(i) + 0.5) * width
                    let selected = hz == marker
                    if selected {
                        let slot = CGRect(x: x - width / 2, y: 0, width: width, height: height)
                        context.stroke(Path(roundedRect: slot, cornerRadius: 4), with: .color(ink), lineWidth: 1.5)
                    }
                    if i < values.count, values[i] > -90 {
                        let h = max(1, height * CGFloat(values[i] + 90) / 90)
                        let rect = CGRect(x: x - width * 0.33, y: height - h, width: width * 0.66, height: h)
                        context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(fill))
                    }
                    if [100, 250, 500, 1000, 2000, 4000, 8000].contains(hz) {
                        let label = hz < 1000 ? "\(hz)" : "\(hz / 1000)k"
                        let text = Text(label).font(selected ? .caption.bold() : .caption).foregroundColor(selected ? fill : ink)
                        context.draw(text, at: CGPoint(x: x, y: size.height - 7))
                    }
                }
                context.draw(Text("Hz").font(.caption).foregroundColor(ink),
                             at: CGPoint(x: size.width, y: size.height - 7), anchor: .trailing)
            }.frame(height: 72)
        }
        .font(.caption.monospacedDigit()).foregroundStyle(ink)
        .padding(.horizontal, theme == nil ? 0 : 10).padding(.vertical, theme == nil ? 0 : 6)
        .background(theme.map { Color(hex: $0.colors["meter.background"]!) } ?? .clear, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.t("Spectrum"))
        .accessibilityValue(summary)
        .help(summary + "\n" + model.t("Spectrum help"))
    }
}
