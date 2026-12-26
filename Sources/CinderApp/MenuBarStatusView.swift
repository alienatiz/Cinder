import SwiftUI
import AppKit
import CinderCore

/// Uses the app's existing playback owner; closing either view cannot end a session.
@MainActor struct MenuBarStatusView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var display: PlaybackDisplay
    @Environment(\.openWindow) private var openWindow
    @State private var editingDuration = false
    @State private var pendingGain: GainPresetConfirmation?

    init(model: AppModel) { self.model = model; self.display = model.playbackDisplay }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: model.playbackSymbol).font(.title2).frame(width: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Cinder · " + model.t("Quick Play Lite")).font(.headline)
                    Text(model.playbackStatus).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            if model.isLocked, let earphone = model.activeEarphone {
                Label(earphone.name, systemImage: "headphones").lineLimit(1).truncationMode(.middle)
            } else if !model.isLocked, !model.earphones.profiles.isEmpty {
                EarphonePicker(model: model, pending: $pendingGain)
            }
            if model.state.locksSettings || model.armed != nil || model.checkingOutput {
                Label(model.device?.name ?? model.t("Select output"), systemImage: "speaker.wave.2")
                    .lineLimit(1).truncationMode(.middle)
            } else {
                MenuQuickPlaySettings(model: model, editingDuration: $editingDuration)
            }
            if model.checkingOutput {
                Text(model.outputCheckLabel + " · " + GainPolicy.display(GainPolicy.outputCheck(model.settings.gainDB)))
            } else if let target = model.armed {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    timeRow("Starts in", seconds: max(0, target.timeIntervalSince(context.date)))
                }
                Text(model.sessionDate(target)).foregroundStyle(.secondary)
            } else if model.state.locksSettings {
                timeRow("Remaining", seconds: max(0, model.sessionDurationSeconds - display.snapshot.elapsed))
                ProgressView(value: min(1, max(0, display.snapshot.elapsed / model.sessionDurationSeconds)))
                    .accessibilityLabel(Text(model.t("Current Progress")))
                let position = max(0, display.snapshot.elapsed - (model.state == .completed ? 0.001 : 0))
                Text(model.settings.selectedProgram == .fullCycle
                    ? model.stageName(Cycle.step(at: position)) : model.t(model.settings.selectedProgram.label))
                    .foregroundStyle(.secondary)
                UpcomingStageView(model: model, elapsed: display.snapshot.elapsed)
            }
            if let result = model.finishedSession, !model.checkingOutput {
                SessionResultView(model: model, record: result, compact: true)
            } else if let run = model.planRun, run.isActive || run.phase == .completed {
                Text(String(format: model.t("%d of %d sessions completed"), run.completedSessions, run.sessions.count))
                    .font(.callout).foregroundStyle(.secondary)
            }
            if model.armed != nil {
                Text(model.planSummary).font(.callout).foregroundStyle(.secondary)
            }
            if !model.state.locksSettings && !model.checkingOutput {
                Text(model.t(model.settings.selectedProgram.label)).font(.callout).foregroundStyle(.secondary)
            }
            if !model.checkingOutput {
                Text(model.t("App gain") + " · " + GainPolicy.display(model.settings.gainDB))
                    .font(.callout).foregroundStyle(.secondary)
            }
            if model.boost.band != .off {
                HStack {
                    Text(model.t("Band boost") + " · " + model.t(model.boost.band.label) + " +\(model.boost.db) dB")
                    Spacer()
                    Button(model.t("Off")) { model.setBoost(BandBoost()) }.disabled(!model.canAdjustBoost)
                }.font(.callout)
            }
            if !model.state.locksSettings, !model.checkingOutput, model.settings.selectedProgram.usesMusic {
                Text(model.musicSummary).font(.caption).foregroundStyle(.secondary).lineLimit(2).help(model.musicSummary)
            }
            if !model.state.locksSettings, !model.checkingOutput, let issue = model.musicProblem {
                Text(issue).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if let error = model.error {
                Text(model.t(error)).font(.callout).foregroundStyle(.red).lineLimit(3)
            }
            PlaybackButtons(model: model, editing: editingDuration)
                .frame(maxWidth: .infinity)
            Divider()
            HStack {
                Button(model.t("Open Cinder")) {
                    openWindow(id: "main")
                    NSApp.activate()
                }
                CompactPlayerButton(model: model)
                Spacer()
                Button(model.t("Quit Cinder")) { NSApp.terminate(nil) }
                    .help(model.t("Quit stops playback and cancels pending sessions."))
            }
            Text(model.t("Closing the window keeps playback and schedules running."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(width: 340)
        .modifier(GainPresetPrompt(model: model, pending: $pendingGain))
        .onChange(of: model.isLocked) { _, locked in if locked { editingDuration = false } }
        .onDisappear { editingDuration = false; pendingGain = nil }
    }

    private func timeRow(_ title: String, seconds: Double) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(model.t(title)).foregroundStyle(.secondary)
            Spacer()
            Text(Cycle.time(seconds)).font(.title2).monospacedDigit()
        }
    }
}
