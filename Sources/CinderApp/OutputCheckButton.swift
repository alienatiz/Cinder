import SwiftUI
import CinderCore

struct OutputCheckButton: View {
    @ObservedObject var model: AppModel
    @State private var confirming = false

    var body: some View {
        if model.checkingOutput {
            Button(action: model.stop) {
                Label(model.t("Stop"), systemImage: "stop.fill")
            }.help(model.outputCheckLabel)
        } else if let record = model.sessionRecorder?.record {
            DiagnosticsButton(model: model, record: record)
        } else if !model.isLocked {
            Button { confirming = true } label: {
                Label(model.t("Output check"), systemImage: "speaker.wave.2")
            }
            .fixedSize().disabled(!model.canCheckOutput)
            .help(model.rateProblem ?? model.t("Output check"))
            .popover(isPresented: $confirming) {
                OutputCheckOptions(model: model) { confirming = false }
            }
            .onChange(of: model.selectedUID) { _, _ in confirming = false }
            .onDisappear { confirming = false }
        }
    }
}

struct OutputCheckOptions: View {
    @ObservedObject var model: AppModel
    var close: () -> Void
    @State private var check: OutputCheck = .mono

    private var checkDetails: String {
        switch check {
        case .sweep: "100 Hz–10 kHz"
        case .bass: "50–150 Hz"
        default: model.t(check.hint)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(model.device?.name ?? model.t("Select output"), systemImage: "speaker.wave.2")
                .font(.headline).lineLimit(2).truncationMode(.middle)
            HStack {
                Text(model.t("App gain")).foregroundStyle(.secondary)
                Spacer()
                Text(GainPolicy.display(GainPolicy.outputCheck(model.settings.gainDB))).monospacedDigit()
            }
            Button {
                close()
                model.showingEarphoneCheck = true
            } label: {
                Label(model.t("New earphone check"), systemImage: "earbuds")
                Spacer()
                Text("0:30").monospacedDigit().foregroundStyle(.secondary)
                Image(systemName: "chevron.right").accessibilityHidden(true)
            }
            .controlSize(.large)
            .disabled(!model.canCheckOutput || !model.stereoAvailable)
            .help(model.t("Guided check help"))
            Divider()
            Picker(model.t("Output check"), selection: $check) {
                ForEach(OutputCheck.allCases, id: \.self) { mode in
                    Text(model.t(mode.label)).tag(mode).disabled(mode.requiresStereo && !model.stereoAvailable)
                }
            }
            .help(checkDetails).accessibilityHint(Text(checkDetails))
            Text(model.t(check.hint)).fixedSize(horizontal: false, vertical: true)
            if !model.stereoAvailable {
                Label(model.t("Mono output detected. Stereo checks are unavailable."), systemImage: "info.circle")
                    .background { InfoHelpTag(text: model.t("Stereo check help")).allowsHitTesting(false) }
            }
            Text(model.t("Run with earphones out of your ears. Start with low system/DAC volume."))
                .fixedSize(horizontal: false, vertical: true)
            Text(model.t("This check ends automatically and stays out of session history."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(model.t("Cancel"), action: close).keyboardShortcut(.cancelAction)
                Spacer()
                Button {
                    close()
                    model.checkOutput(check)
                } label: {
                    Label(model.t("Play for 5 seconds"), systemImage: "play.fill")
                }.disabled(!model.canCheckOutput || (check.requiresStereo && !model.stereoAvailable))
            }
        }.padding(20).frame(width: 392)
    }
}

struct OutputCheckProgress: View {
    @ObservedObject var model: AppModel
    let seconds: Int
    @Environment(\.colorScheme) private var scheme
    @Environment(\.cinderTheme) private var theme
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "headphones").font(.largeTitle)
                .foregroundStyle(theme.map { Color(hex: $0.colors["accent"]!) } ?? .ember(for: scheme))
                .accessibilityHidden(true)
            Text(model.outputCheckLabel).font(.title2.weight(.semibold))
            Text(Cycle.time(Double(seconds))).font(.system(size: 40, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Text(model.t("Output check") + " " + GainPolicy.display(GainPolicy.outputCheck(model.settings.gainDB)))
                .foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}
