import SwiftUI
import AppKit
import Combine
import CinderCore

/// Uses the app's existing playback owner; closing either view cannot end a session.
@MainActor struct MenuBarStatusView: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var editingDuration = false
    @State private var pendingGain: GainPresetConfirmation?
    @State private var elapsed: Int

    init(model: AppModel) {
        self.model = model
        _elapsed = State(initialValue: Int(model.snapshot.elapsed))
    }

    private var accent: Color {
        Color.playbackAccent(model.customTheme, scheme)
    }

    private var active: Bool { model.musicTransport.active || model.state.locksSettings || model.armed != nil || model.checkingOutput }

    var body: some View {
        let status = model.menuBarStatus(elapsed: elapsed)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: model.showsMusicControls && !active ? "music.note" : status.symbol)
                    .foregroundStyle(accent).accessibilityHidden(true)
                Text("Cinder").font(.headline).fixedSize()
                Spacer()
                if !model.isLocked && !editingDuration {
                    MusicModePicker(model: model)
                } else {
                    Text(active || model.state == .failed || model.device == nil ? status.label : model.t("Quick Play"))
                        .font(.callout.weight(.medium)).multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            if model.showsMusicControls {
                MusicMiniPlayer(model: model, transport: model.musicTransport)
            } else if active {
                session
            } else {
                if !model.earphones.profiles.isEmpty {
                    HStack {
                        Text(model.t("Earphones")).foregroundStyle(model.secondaryText).fixedSize()
                        Spacer(minLength: 10)
                        EarphonePicker(model: model, pending: $pendingGain).labelsHidden()
                            .help(model.activeEarphone?.name ?? model.t("No profile"))
                    }
                }
                MenuQuickPlaySettings(model: model, editingDuration: $editingDuration)
                signalAndGain(model.t(model.settings.selectedProgram.label))
                if model.settings.selectedProgram.usesMusic, model.musicProblem != model.musicSummary {
                    let fallback = model.settings.selectedMusicSource == .library && model.selectedMusic.isEmpty
                    Text(fallback ? model.t("Pink noise in step 4") : model.musicSummary)
                        .font(.callout).foregroundStyle(model.secondaryText)
                        .lineLimit(2).help(model.musicSummary)
                        .accessibilityHint(Text(fallback ? model.musicSummary : ""))
                }
                if !editingDuration, let issue = model.startIssue { warning(issue) }
            }
            if let error = model.error { warning(model.t(error)) }
            if !model.showsMusicControls, !active {
                playback
                if let result = model.finishedSession, !editingDuration {
                    SessionResultView(model: model, record: result, compact: true)
                }
            }
            Divider()
            HStack {
                Button(model.t("Open Cinder")) {
                    model.selectMusicTabIfNeeded()
                    model.presentWindow?(.main)
                }
                CompactPlayerButton(model: model)
                Spacer()
                Button(model.t("Quit Cinder")) { NSApp.terminate(nil) }
                    .help(model.t("Quit stops playback and cancels pending sessions."))
            }
            .controlSize(.large)
            .buttonStyle(PlaybackButtonStyle())
            if active {
                Text(model.t("Quit stops playback and cancels pending sessions."))
                    .font(.callout).foregroundStyle(model.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(width: 356)
        .background(model.customTheme.map { Color(hex: $0.colors["window.background"]!) } ?? .clear)
        .foregroundStyle(model.customTheme.map { Color(hex: $0.colors["text.primary"]!) } ?? Color.primary)
        .tint(accent)
        .environment(\.menuBarControls, true)
        .environment(\.cinderTheme, model.customTheme)
        .environment(\.colorScheme, model.customTheme.map { $0.prefersDark ? .dark : .light } ?? scheme)
        .modifier(GainPresetPrompt(model: model, pending: $pendingGain))
        .onReceive(model.playbackDisplay.$snapshot.map { Int($0.elapsed) }.removeDuplicates()) { elapsed = $0 }
        .onChange(of: model.isLocked) { _, locked in if locked { editingDuration = false } }
        .onDisappear { editingDuration = false; pendingGain = nil }
    }

    private var playback: some View {
        HStack(spacing: 12) {
            PlaybackButtons(model: model, editing: editingDuration)
            if model.state == .playing, let id = model.sessionRecorder?.record.id {
                Button { model.markPlaybackGap(for: id) } label: {
                    Label(model.t("Mark a gap"), systemImage: "flag")
                        .labelStyle(.iconOnly).frame(minHeight: 24)
                }
                .controlSize(.large)
                .buttonStyle(PlaybackButtonStyle())
                .help(model.t("Mark a gap"))
            }
        }.frame(maxWidth: .infinity)
    }

    @ViewBuilder private var session: some View {
        if let target = model.armed {
            ScheduleCountdown(display: model.scheduleDisplay) { now in
                clock(model.t(model.planRun?.nextStart == nil ? "Starts in" : "Next session"),
                      seconds: ceil(max(0, target.timeIntervalSince(now))))
            }
            detail("Start time", model.sessionDate(target))
        } else if model.state.locksSettings, !model.checkingOutput {
            let duration = max(1, Int(ceil(model.sessionDurationSeconds)))
            let position = min(duration, max(0, elapsed))
            HStack(spacing: 14) {
                let percent = "\(position * 100 / duration)%"
                ZStack {
                    Circle().stroke(accent.opacity(0.18), lineWidth: 5)
                    Circle().trim(from: 0, to: Double(position) / Double(duration))
                        .stroke(accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(verbatim: percent).font(.headline.monospacedDigit())
                }
                .frame(width: 64, height: 64).padding(3)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(model.t("Session progress"))
                .accessibilityValue(percent)
                VStack(alignment: .leading, spacing: 3) {
                    clock(model.t("Remaining session time"), seconds: Double(duration - position), alignment: .leading)
                    UpcomingStageView(model: model, elapsed: Double(position))
                        .foregroundStyle(model.secondaryText)
                }
            }
        }
        playback
        Divider()
        VStack(spacing: 7) {
            if let earphone = model.activeEarphone { detail("Earphones", earphone.name) }
            detail("Output device", model.device?.name ?? model.t("Select output"))
            if model.checkingOutput {
                detail("Output check", model.outputCheckLabel)
                detail("App gain", GainPolicy.display(GainPolicy.outputCheck(model.settings.gainDB)))
            } else {
                let stage = model.state.locksSettings && model.settings.selectedProgram == .fullCycle
                    ? model.stageName(Cycle.step(at: Double(elapsed))) : model.t(model.settings.selectedProgram.label)
                signalAndGain(stage)
                if let end = model.estimatedPlanEnd(at: .now) {
                    detail("Plan finish time", model.sessionDate(end))
                }
            }
        }
        if model.boost.band != .off {
            HStack {
                Text(model.t(model.boost.band.label) + " +\(model.boost.db) dB")
                Spacer()
                Button(model.t("Off")) { model.setBoost(BandBoost()) }
                    .controlSize(.large)
                    .buttonStyle(PlaybackButtonStyle())
                    .disabled(!model.canAdjustBoost)
            }
        }
        if let run = model.planRun, run.isActive {
            Text(String(format: model.t("%d of %d sessions completed"), run.completedSessions, run.sessions.count))
                .font(.callout).foregroundStyle(model.secondaryText)
        } else if model.armed != nil {
            Text(model.planSummary).help(model.planDetail).accessibilityHint(Text(model.planDetail)).font(.callout).foregroundStyle(model.secondaryText)
        }
    }

    private func clock(_ title: String, seconds: Double, alignment: HorizontalAlignment = .center) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(title).font(.callout).foregroundStyle(model.secondaryText)
            Text(Cycle.time(seconds)).font(.system(size: 38, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(Cycle.time(seconds))
    }

    private func signalAndGain(_ signal: String) -> some View {
        VStack(spacing: 7) {
            detail("Action", signal)
            detail("App gain", GainPolicy.display(model.settings.gainDB))
        }
    }

    private func detail(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(model.t(title)).foregroundStyle(model.secondaryText).fixedSize()
            Spacer(minLength: 0)
            Text(value).lineLimit(1).truncationMode(.middle).monospacedDigit().help(value)
        }
        .accessibilityElement(children: .combine)
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.callout).lineLimit(3).help(text)
    }
}
