import SwiftUI
import AppKit
import CinderCore

struct CompactPlayerButton: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            openWindow(id: "compact")
            NSApp.activate()
        } label: {
            Label(model.t("Compact Player"), systemImage: "pip.enter")
        }
        .labelStyle(.iconOnly).controlSize(.large)
        .help(model.t("Compact Player") + " (⌘5)")
    }
}

/// The compact window is a second view of the same engine and schedule.
struct CompactClock {
    let label: String
    private(set) var detail: String?
    let seconds: Double
    let progress: Double

    @MainActor init(model: AppModel, now: Date) {
        let player = model.musicTransport
        if player.active {
            label = player.title
            seconds = max(0, player.duration - player.position)
            progress = min(1, player.position / max(0.01, player.duration))
        } else if let check = model.outputCheckSeconds {
            label = model.outputCheckLabel
            seconds = Double(check)
            progress = 1 - seconds / Double(max(1, model.checkDuration))
        } else if let target = model.armed {
            label = model.t(model.planRun?.nextStart == nil ? "Starts in" : "Next session")
            seconds = ceil(max(0, target.timeIntervalSince(now)))
            progress = 0
        } else if model.state.locksSettings {
            let stage = model.settings.selectedProgram == .fullCycle
                ? model.stageName(Cycle.step(at: model.snapshot.elapsed))
                : model.t(model.settings.selectedProgram.label)
            label = model.state == .playing ? stage : model.playbackStatus
            // Match the menu bar's whole-second clock, including fractional session goals.
            seconds = max(0, ceil(model.sessionDurationSeconds) - floor(model.snapshot.elapsed))
            progress = min(1, max(0, model.snapshot.elapsed / model.sessionDurationSeconds))
        } else if let result = model.finishedSession {
            label = model.t(result.outcome.label)
            detail = model.t("Signal time")
            seconds = result.signalSeconds
            progress = result.outcome == .completed ? 1 : 0
        } else {
            label = model.t("Playback duration")
            seconds = ceil(model.sessionDurationSeconds)
            progress = 0
        }
    }
}

@MainActor struct CompactPlayerView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var display: PlaybackDisplay
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    init(model: AppModel) {
        self.model = model
        self.display = model.playbackDisplay
    }

    private var accent: Color {
        model.customTheme.map { Color(hex: $0.colors["accent"]!) } ?? .ember(for: scheme)
    }

    var body: some View {
        VStack(spacing: 12) {
            if model.showsMusicControls {
                HStack {
                    if model.musicTransport.active {
                        let status = model.musicTransport.busy ? "Checking music…" :
                            (model.musicTransport.playing ? "playing" : "paused")
                        Label(model.t(status), systemImage: model.playbackSymbol)
                            .font(.headline).foregroundStyle(accent)
                        Spacer()
                        MusicRemaining(model: model, transport: model.musicTransport)
                    } else {
                        MusicModePicker(model: model)
                        Spacer()
                    }
                    openMain
                }.frame(minHeight: 30)
                MusicMiniPlayer(model: model, transport: model.musicTransport)
            } else {
                burnIn
            }
        }
        .padding(18)
        .frame(width: 356)
        .background(model.customTheme.map { Color(hex: $0.colors["window.background"]!) } ?? Color(nsColor: .windowBackgroundColor))
        .foregroundStyle(model.customTheme.map { Color(hex: $0.colors["text.primary"]!) } ?? Color.primary)
        .buttonStyle(PlaybackButtonStyle())
        .environment(\.cinderTheme, model.customTheme)
        .environment(\.colorScheme, model.customTheme.map { $0.prefersDark ? .dark : .light } ?? scheme)
    }

    private var openMain: some View {
        Button {
            model.selectMusicTabIfNeeded()
            openWindow(id: "main")
            NSApp.activate()
        } label: {
            Label(model.t("Open Cinder"), systemImage: "arrow.up.left.and.arrow.down.right")
        }.labelStyle(.iconOnly).controlSize(.large).help(model.t("Open Cinder"))
    }

    @ViewBuilder private var burnIn: some View {
        let gain = model.checkingOutput ? GainPolicy.outputCheck(model.settings.gainDB) : model.settings.gainDB
        let output = model.device?.name ?? model.t("Select an output device first.")
        if !model.isLocked {
            HStack {
                MusicModePicker(model: model)
                Spacer()
                openMain
            }
        }
        HStack(spacing: 14) {
            if model.armed != nil {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    clock(CompactClock(model: model, now: context.date))
                }
            } else {
                clock(CompactClock(model: model, now: .now))
            }
            Spacer(minLength: 0)
            if model.isLocked { openMain }
        }
        HStack {
            Label(output, systemImage: "speaker.wave.2")
                .lineLimit(1).truncationMode(.middle).help(output)
            Spacer(minLength: 0)
            Text(GainPolicy.display(gain)).monospacedDigit().fixedSize()
        }.font(.callout).foregroundStyle(.secondary)
        if let problem = model.error ?? (model.isLocked ? nil : model.musicProblem) {
            Label(model.t(problem), systemImage: "exclamationmark.triangle")
                .font(.callout).lineLimit(2).help(model.t(problem))
        }
        PlaybackButtons(model: model)
    }

    private func clock(_ time: CompactClock) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(accent.opacity(contrast == .increased ? 0.45 : 0.17), lineWidth: 4)
                Circle().trim(from: 0, to: time.progress)
                    .stroke(accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: model.playbackSymbol).font(.title2).foregroundStyle(accent)
            }.frame(width: 48, height: 48).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(time.label).font(.callout.weight(.medium)).lineLimit(1)
                Text(Cycle.time(time.seconds)).font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .accessibilityElement(children: .combine)
        .help(time.detail ?? time.label)
        .accessibilityHint(Text(time.detail ?? ""))
        .accessibilityLabel(time.label)
        .accessibilityValue(Cycle.time(time.seconds))
    }
}

private struct MusicRemaining: View {
    @ObservedObject var model: AppModel
    @ObservedObject var transport: MusicTransport

    var body: some View {
        let remaining = Cycle.time(CompactClock(model: model, now: .now).seconds)
        Text("−" + remaining).monospacedDigit()
            .accessibilityLabel(model.t("Remaining"))
            .accessibilityValue(remaining)
            .help(model.t("Remaining"))
    }
}
