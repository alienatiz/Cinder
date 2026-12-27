import SwiftUI
import CinderAudio
import CinderPlatform

struct FormatComparison: View {
    @ObservedObject var model: AppModel
    let source: MusicInspection
    let output: PhysicalOutput?

    private func rate(_ value: Double?) -> String {
        guard let value else { return model.t("Not reported") }
        return (value / 1000).formatted(.number.precision(.fractionLength(0...2))) + " kb/s"
    }

    private func depth(_ value: UInt32?) -> String {
        guard let value, value > 0 else { return model.t("Not reported") }
        return String(format: model.t("%d-bit"), Int(value))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(model.t("Compare formats")).font(.title3.weight(.semibold))
                Spacer()
                InfoHint(summary: model.t("Format tooltip"), text: model.t("Format help"))
            }
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 12) {
                GridRow {
                    Text(model.t("Format parameter"))
                    Text(model.t("Source format"))
                    Text(model.t("Physical output"))
                    Text(model.t("Comparison"))
                }.font(.headline)
                Divider()
                values("Track sample rate", AppModel.sampleRateText(source.sampleRate),
                       output.map { AppModel.sampleRateText($0.sampleRate) } ?? model.t("Not reported"),
                       output.map { $0.sampleRate == source.sampleRate })
                values("Bit depth", depth(source.bits), depth(output?.bits),
                       source.bits > 0 ? output?.bits.map { $0 == source.bits } : nil)
                values("Format channels", String(source.channels),
                       output.map { String($0.channels) } ?? model.t("Not reported"),
                       output.map { $0.channels == source.channels })
                values("PCM bitrate", rate(source.pcmBitRate), rate(output?.pcmBitRate), pcmMatches)
            }.monospacedDigit().fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack {
                Text(source.format).font(.headline)
                Text(model.t("File bitrate"))
                Text(rate(source.fileBitRate)).monospacedDigit()
            }
            Text(model.t("Format caution")).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var pcmMatches: Bool? {
        guard let a = source.pcmBitRate, let b = output?.pcmBitRate else { return nil }
        return a == b
    }

    private func values(_ title: String, _ input: String, _ device: String, _ match: Bool?) -> some View {
        GridRow {
            Text(model.t(title))
            Text(input)
            Text(device)
            if let match {
                Label(model.t(match ? "Format match" : "Format differs"),
                      systemImage: match ? "checkmark.circle" : "arrow.right.arrow.left")
            } else {
                Text(model.t("Cannot compare")).foregroundStyle(.secondary)
            }
        }.accessibilityElement(children: .combine)
    }
}
