import SwiftUI
import CinderCore

struct EarphoneCheckView: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @State private var heard: Set<OutputCheck> = []
    @State private var verdict: EarphoneCheckResult.Verdict?
    @State private var note = ""
    @State private var issue: String?
    @State private var startedHere = false

    private let checks = OutputCheck.earphoneChecks
    private var running: Bool { startedHere && model.checkingOutput }
    private var canPlay: Bool { model.canCheckOutput && model.stereoAvailable }
    private var complete: Bool { checks.allSatisfy(heard.contains) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(model.t("New earphone check"), systemImage: "earbuds")
                    .font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                if running, let seconds = model.outputCheckSeconds {
                    Text(Cycle.time(Double(seconds))).font(.title3.monospacedDigit())
                        .accessibilityLabel(model.t("Remaining") + " " + Cycle.time(Double(seconds)))
                }
            }
            HStack {
                Text(model.device?.name ?? model.t("Select output")).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(model.t("App gain") + " " + GainPolicy.display(GainPolicy.outputCheck(model.settings.gainDB)))
                    .monospacedDigit().fixedSize()
            }
            Text(model.t("Run with earphones out of your ears. Start with low system/DAC volume."))
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            Divider()
            VStack(spacing: 4) {
                ForEach(checks, id: \.self) { check in row(check) }
            }
            Divider()
            if let profile = model.activeEarphone {
                HStack {
                    Label(profile.name, systemImage: "headphones").lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Picker(model.t("Your result"), selection: $verdict) {
                        Text(model.t("Your result")).tag(EarphoneCheckResult.Verdict?.none)
                        ForEach(EarphoneCheckResult.Verdict.allCases, id: \.self) { value in
                            Text(model.t(value.label)).tag(Optional(value))
                        }
                    }.labelsHidden().fixedSize().disabled(!complete || running)
                }
                TextField(model.t("Check note"), text: $note)
                    .onChange(of: note) { _, text in
                        if text.count > 240 { note = String(text.prefix(240)) }
                    }
                Text(model.t(profile.lastCheck == nil ? "Save check help" : "Replace check help"))
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text(model.t("Select profile to save checks")).font(.callout).foregroundStyle(.secondary)
            }
            if let problem = issue ?? model.outputProblem ?? model.error ?? model.historyError {
                Label(problem, systemImage: "exclamationmark.triangle").font(.callout).lineLimit(2).help(problem)
            }
            HStack {
                Button(model.t("Done")) { close() }.keyboardShortcut(.cancelAction)
                Spacer()
                if running {
                    Button(action: model.stop) {
                        Label(model.t("Stop"), systemImage: "stop.fill")
                    }.buttonStyle(PlaybackButtonStyle(prominent: true))
                } else {
                    Button { play(checks) } label: {
                        Label(model.t("Play all checks"), systemImage: "play.fill")
                    }.buttonStyle(PlaybackButtonStyle(prominent: !complete)).disabled(!canPlay)
                    if let profile = model.activeEarphone {
                        Button(model.t("Save result")) {
                            guard let verdict else { return }
                            do {
                                try model.saveCheckResult(.init(verdict: verdict, note: note), for: profile.id)
                                dismiss()
                            } catch { issue = model.t(error.localizedDescription) }
                        }
                        .buttonStyle(PlaybackButtonStyle(prominent: complete && verdict != nil))
                        .disabled(!complete || verdict == nil || !model.canChangeEarphones)
                    }
                }
            }.controlSize(.large)
        }
        .padding(22).frame(width: 558).fixedSize(horizontal: false, vertical: true)
        .onChange(of: model.activeEarphone?.id) { _, _ in close() }
        .onChange(of: model.selectedUID) { _, _ in close() }
        .onChange(of: model.checkingOutput) { _, checking in if !checking { startedHere = false } }
        .onDisappear { if running { model.stop() } }
    }

    private func row(_ check: OutputCheck) -> some View {
        let current = running && model.outputCheck == check
        let played = heard.contains(check)
        let symbol = current ? "waveform" : (played ? "checkmark.circle" : "circle")
        let label = model.t(check.label)
        let action = model.t("Play for 5 seconds") + " — " + label
        return HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 22)
                .foregroundStyle(current ? Color.playbackAccent(model.customTheme, scheme) : Color.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(current ? model.outputCheckLabel : label)
                    .font(.body.weight(current ? .bold : .medium))
                Text(model.t(check.guide)).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(model.t(current ? "playing" : (played ? "Played check" : "")))
            Spacer(minLength: 4)
            Button { play([check]) } label: {
                Image(systemName: played ? "arrow.clockwise" : "play.fill").frame(width: 24, height: 24)
            }
            .disabled(!canPlay).accessibilityLabel(action).help(action)
        }.frame(minHeight: 40)
    }

    private func play(_ selected: [OutputCheck]) {
        guard canPlay else { return }
        issue = nil
        startedHere = true
        model.runOutputChecks(selected) { heard.formUnion(selected) }
    }

    private func close() {
        if running { model.stop() }
        dismiss()
    }
}

private extension OutputCheck {
    var guide: String {
        switch self {
        case .alternate: "Check left and right"
        case .mono: "Check center"
        case .bass: "Check bass"
        case .sweep: "Check sweep"
        case .inverted: "Check polarity"
        case .silence: "Check silence"
        default: hint
        }
    }
}
