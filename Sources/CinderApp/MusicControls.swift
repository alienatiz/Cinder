import SwiftUI
import CinderCore

/// Selection is shared by the two small players. Changing modes never starts audio.
struct MusicModePicker: View {
    @ObservedObject var model: AppModel

    var body: some View {
        GlassSegmentedPicker(label: model.t("Playback"), id: "playback-mode", values: [false, true],
                             selection: Binding(get: { model.showsMusicControls }, set: { model.chooseMusicControls($0) })) {
            model.t($0 ? "Music" : "Quick Play")
        }.disabled(model.isLocked)
    }
}

struct MusicTimeline: View {
    @ObservedObject var model: AppModel
    @ObservedObject var transport: MusicTransport
    @State private var scrub: Double?

    var body: some View {
        HStack {
            Text(Cycle.time(scrub ?? transport.position))
            Slider(value: Binding(get: { scrub ?? transport.position }, set: { scrub = $0 }),
                   in: 0...max(0.01, transport.duration), onEditingChanged: { editing in
                if !editing, let scrub { transport.seek(scrub); self.scrub = nil }
            })
            .disabled(transport.source == nil)
            .accessibilityLabel(model.t("Track position"))
            .accessibilityValue(Cycle.time(scrub ?? transport.position))
            Text(Cycle.time(transport.duration))
        }
        .monospacedDigit()
        .onChange(of: transport.index) { _, _ in scrub = nil }
        .onChange(of: transport.source?.path) { _, _ in scrub = nil }
    }
}

struct MusicButtons: View {
    @ObservedObject var model: AppModel
    @ObservedObject var transport: MusicTransport
    let compact: Bool

    private var play: some View {
        let action = model.t(transport.playing ? "Pause" : transport.phase == .paused ? "Resume" : "Play")
        return Button(action: transport.toggle) {
            Label(action, systemImage: transport.playing ? "pause.fill" : "play.fill")
                .frame(minWidth: compact ? 72 : 90, minHeight: 26)
        }
        .buttonStyle(PlaybackButtonStyle(prominent: true))
        .disabled(!transport.canPlay)
        .help(action)
    }

    private func step(_ offset: Int) -> some View {
        let title = model.t(offset < 0 ? "Previous track" : "Next track")
        return Button { transport.skip(offset) } label: {
            Label(title, systemImage: offset < 0 ? "backward.end.fill" : "forward.end.fill")
                .labelStyle(.iconOnly).frame(minWidth: 24, minHeight: 26)
        }
        .disabled(transport.busy || !transport.queue.indices.contains(transport.index + offset))
        .help(title)
    }

    var body: some View {
        HStack(spacing: compact ? 8 : 10) {
            step(-1)
            if compact { play } else { play.keyboardShortcut(.space, modifiers: []) }
            Button(action: transport.stopPlayback) {
                Label(model.t("Stop"), systemImage: "stop.fill")
                    .labelStyle(.iconOnly).frame(minWidth: 24, minHeight: 26)
            }.disabled(!transport.canStop).help(model.t("Stop"))
            step(1)
        }
        .buttonStyle(PlaybackButtonStyle())
        .controlSize(.large)
    }
}

struct MusicMiniPlayer: View {
    @ObservedObject var model: AppModel
    @ObservedObject var transport: MusicTransport

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Label(transport.title, systemImage: transport.playing ? "waveform" : "music.note")
                    .font(.headline).lineLimit(1).truncationMode(.middle).help(transport.title)
                Spacer(minLength: 8)
                if !transport.queue.isEmpty {
                    Text("\(transport.index + 1) / \(transport.queue.count)").monospacedDigit().foregroundStyle(.secondary)
                }
            }
            MusicTimeline(model: model, transport: transport).font(.callout)
            MusicButtons(model: model, transport: transport, compact: true)
            HStack {
                let output = model.device?.name ?? model.t("Select an output device first.")
                Label(output, systemImage: "speaker.wave.2").lineLimit(1).truncationMode(.middle).help(output)
                Spacer(minLength: 8)
                Text(GainPolicy.display(transport.gain)).monospacedDigit().fixedSize()
                    .help(model.t("Player gain"))
            }.font(.callout).foregroundStyle(.secondary)
            if let issue = transport.issue ?? model.outputProblem {
                Label(model.t(issue), systemImage: "exclamationmark.triangle")
                    .font(.callout).lineLimit(2).help(model.t(issue))
            }
        }
    }
}
