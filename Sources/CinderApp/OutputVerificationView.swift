import SwiftUI
import CinderCore
import CinderStorage

struct OutputVerificationView: View {
    @ObservedObject var model: AppModel
    @State private var page = 0
    @State private var confirming = false

    private func path(_ render: Double, _ output: Double) -> String {
        let rate = AppModel.sampleRateText(output)
        return render == output ? rate : AppModel.sampleRateText(render) + " → " + rate
    }

    var body: some View {
        let entries = model.localOutputChecks
        let pages = max(1, (entries.count + 2) / 3)
        VStack(spacing: 12) {
            Panel(title: model.t("Model tests"), compact: true, accessory: {
                InfoHint(summary: model.t("Model tests tooltip"), text: model.t("Model tests help"))
            }) {
                if let result = model.verifiedOutput {
                    ForEach(result.paths.indices, id: \.self) { index in
                        let item = result.paths[index]
                        HStack {
                            Label(path(item.render, item.device), systemImage: "checkmark.circle")
                            Spacer()
                            Text(Cycle.time(Double(item.seconds)))
                        }.monospacedDigit().accessibilityElement(children: .combine)
                    }
                    Text(result.system).font(.callout).foregroundStyle(.secondary)
                } else {
                    Text(model.t("No model tests")).foregroundStyle(.secondary)
                }
            }
            Panel(title: model.t("Played on this Mac"), compact: true, accessory: {
                InfoHint(summary: model.t("Output history tooltip"), text: model.t("Output history help"))
            }) {
                if model.outputLogUnavailable {
                    Label(model.t("Output history error"), systemImage: "exclamationmark.triangle")
                }
                if entries.isEmpty {
                    Text(model.t("No local playback")).foregroundStyle(.secondary)
                } else {
                    PagedRows(page: $page, count: pages) { index in
                        VStack(spacing: 10) {
                            ForEach(Array(entries.dropFirst(index * 3).prefix(3)), id: \.self) { entry in
                                row(entry)
                            }
                        }
                    }.frame(height: 156)
                    HStack {
                        if pages > 1 { PageControls(model: model, page: $page, count: pages) }
                        Spacer()
                        Button(model.t("Clear output history"), role: .destructive) { confirming = true }
                            .disabled(model.isLocked || model.outputLogUnavailable)
                            .confirmationDialog(model.t("Clear output question"), isPresented: $confirming,
                                                titleVisibility: .visible, presenting: model.device?.uid) { uid in
                                Button(model.t("Delete"), role: .destructive) { model.clearOutputLog(for: uid) }
                                Button(model.t("Cancel"), role: .cancel) {}
                            } message: { _ in Text(model.t("Clear output detail")) }
                    }
                }
            }
        }.frame(maxWidth: .infinity)
    }

    private func row(_ entry: OutputPlaybackLog.Entry) -> some View {
        VStack(spacing: 4) {
            HStack {
                Label(path(entry.render, entry.device), systemImage: entry.flagged ? "exclamationmark.triangle" : "waveform")
                    .font(.headline).monospacedDigit()
                Spacer()
                Text(model.t(entry.flagged ? "Review playback" : entry.check ? "Output check" : "Burn-in session"))
            }
            HStack {
                Text(model.sessionDate(entry.date))
                Spacer()
                Text(Cycle.time(entry.seconds)).monospacedDigit()
            }.font(.callout).foregroundStyle(.secondary)
        }.accessibilityElement(children: .combine)
    }
}
