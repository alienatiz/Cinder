import SwiftUI
import CinderCore

struct MusicView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if model.musicAdvanced {
            AdvancedMusicView(model: model)
        } else {
            MusicPlayerView(model: model, transport: model.musicTransport)
        }
    }
}

struct AdvancedMusicView: View {
    @ObservedObject var model: AppModel
    @State private var playlistPage = 0
    @Environment(\.colorScheme) private var scheme
    @Environment(\.cinderTheme) private var theme
    private var playlistPages: Int { max(1, (model.playbackMusic.count + 4) / 5) }
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button { model.musicAdvanced = false } label: {
                    Label(model.t("Music player"), systemImage: "chevron.left")
                }
                .controlSize(.large).help(model.t("Player tooltip"))
                .frame(maxWidth: .infinity, alignment: .leading)
                if model.settings.selectedMusicSource == .library && model.music.isEmpty {
                    Text(model.t("Advanced")).font(.headline)
                } else {
                    Picker(model.t("Music source"), selection: Binding(get: { model.settings.selectedMusicSource }, set: { model.selectMusicSource($0) })) {
                        ForEach(MusicSource.allCases, id: \.self) { source in Text(model.t(source.label)).tag(source) }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    .frame(width: 340).disabled(model.isLocked)
                }
                // Match the leading column so the source stays centered without covering Back.
                Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
            }
            if model.settings.selectedMusicSource == .preset {
                PresetMusicView(model: model)
            } else if model.music.isEmpty {
                emptyLibrary
            } else {
                library
            }
        }
    }
    private var emptyLibrary: some View {
        VStack(spacing: 16) {
            if model.libraryBusy {
                ProgressView(model.t("Checking music…"))
            } else {
                let accent = theme.map { Color(hex: $0.colors["accent"]!) } ?? .ember(for: scheme)
                Image(systemName: "music.note.list")
                    .font(.system(size: 42, weight: .medium)).foregroundStyle(accent)
                    .frame(width: 96, height: 96).background(accent.opacity(0.10), in: Circle())
                    .accessibilityHidden(true)
                Text(model.t("Choose music for burn-in")).font(.title.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(model.t("Add tracks from your Mac or choose a built-in preset."))
                HStack(spacing: 12) {
                    Button(action: model.chooseMusic) { Label(model.t("Add music…"), systemImage: "plus") }
                        .disabled(model.isLocked)
                        .buttonStyle(PlaybackButtonStyle(prominent: true))
                    Button { model.selectMusicSource(.preset) } label: {
                        Label(model.t("Preset Music"), systemImage: "waveform")
                    }.disabled(model.isLocked)
                }.controlSize(.large)
                musicLimits
                if model.settings.selectedProgram == .fullCycle {
                    Text(model.musicSummary).foregroundStyle(.secondary)
                }
                if let issue = model.musicProblem, issue != model.musicSummary {
                    Label(issue, systemImage: "exclamationmark.triangle")
                }
            }
        }.multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var musicLimits: some View {
        HStack(spacing: 4) {
            Text(model.t("Up to 10 minutes"))
                .help(model.t("Supported tracks"))
                .accessibilityHint(Text(model.t("Supported tracks")))
            InfoHint(
                summary: model.t("Music limits tooltip"),
                text: model.t("Music supports local files readable by macOS: mono or stereo, 8–96 kHz, up to 10 minutes selected.") + "\n" +
                    model.t("Limits apply to selected tracks only: 10 minutes and 256 MB decoded PCM.") + "\n" +
                    model.t("Library and selection are saved automatically. Files stay in their original locations.")
            )
        }.font(.callout)
    }

    private var library: some View {
        HStack(alignment: .top, spacing: 20) {
            Panel(title: model.t("Music library"), compact: true) {
                HStack {
                    Button(action: model.chooseMusic) { Label(model.t("Add music…"), systemImage: "plus") }
                    Button(model.t("Clear")) { model.replaceMusic([]) }
                    Spacer()
                    Text("\(model.music.count) / 100")
                }.disabled(model.isLocked)
                if model.libraryBusy { ProgressView(model.t("Checking music…")) }
                Text(model.t("Check the tracks to use for burn-in. New files start unchecked."))
                MusicFileList(model: model)
            }
            Panel(title: model.t("Burn-in playlist"), compact: true) {
                HStack {
                    Text(model.playlistSummary)
                        .font(.headline).monospacedDigit().fixedSize()
                    Spacer()
                    Button(model.t("Select playable")) { model.selectPlayableMusic() }
                    Button(model.t("Deselect all")) { model.selectedMusic = []; model.saveMusicLibrary() }
                }.disabled(model.isLocked)
                PagedRows(page: $playlistPage, count: playlistPages) { page in
                    playlist(on: page)
                }.frame(height: 190, alignment: .top)
                if playlistPages > 1 { PageControls(model: model, page: $playlistPage, count: playlistPages) }
                Divider()
                MusicOutputRate(model: model)
                if model.settings.selectedProgram == .fullCycle {
                    Text(model.playbackMusic.isEmpty ? model.musicSummary : model.t("Selected tracks play in this order and repeat during cycle step 4."))
                }
                if let issue = model.playlistLimitIssue ?? model.musicProblem, issue != model.musicSummary {
                    Label(issue, systemImage: "exclamationmark.triangle")
                } else {
                    musicLimits
                }
                HStack(spacing: 4) {
                    Text(model.t("Music processing"))
                    InfoHint(summary: model.t("Music processing tooltip"), text: model.t("Music processing help"))
                }.font(.callout)
            }
        }
    }

    private func playlist(on page: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.playbackMusic.isEmpty {
                ContentUnavailableView(model.t("Select tracks in the library"), systemImage: "waveform")
            }
            ForEach(Array(model.playbackMusic.enumerated()).dropFirst(page * 5).prefix(5), id: \.offset) { index, path in
                HStack {
                    Text("\(index + 1). " + URL(fileURLWithPath: path).lastPathComponent).lineLimit(1).truncationMode(.middle).help(path)
                    Spacer()
                    Button { model.moveMusic(path, offset: -1) } label: {
                        Image(systemName: "arrow.up").accessibilityLabel(model.t("Move up"))
                    }
                    .disabled(model.isLocked || index == 0)
                    .help(model.t("Move up"))
                    Button { model.moveMusic(path, offset: 1) } label: {
                        Image(systemName: "arrow.down").accessibilityLabel(model.t("Move down"))
                    }
                    .disabled(model.isLocked || index == model.playbackMusic.count - 1)
                    .help(model.t("Move down"))
                }.controlSize(.large)
            }
        }
    }
}

struct PresetMusicView: View {
    @ObservedObject var model: AppModel
    private var preset: PresetMusic { model.settings.selectedMusicPreset }
    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            Panel(title: model.t("Preset Music")) {
                HStack(spacing: 4) {
                    Text(model.t("Synthesized instrumental music")).foregroundStyle(.secondary)
                    InfoHint(summary: model.t("Preset music tooltip"), text: model.t("Preset music help"))
                }
                Picker(model.t("Genre"), selection: Binding(get: { model.settings.selectedMusicPreset }, set: { model.selectPresetMusic($0) })) {
                    ForEach(PresetMusic.allCases) { item in Text(item.label).tag(item) }
                }.pickerStyle(.radioGroup).disabled(model.isLocked)
                Divider()
                Text(model.t(preset.descriptionKey)).fixedSize(horizontal: false, vertical: true)
                let loop = String(format: model.t("%d bars at %d BPM, %.1f s loop"), preset.bars, preset.bpm, preset.loopSeconds)
                Text("\(preset.bpm) BPM")
                    .foregroundStyle(.secondary).monospacedDigit()
                    .help(loop).accessibilityHint(Text(loop))
                if preset == .classic { Text(model.t("Classic band plan")).font(.caption).foregroundStyle(.secondary) }
            }
            Panel(title: model.t("Playback")) {
                Label(preset.label, systemImage: "waveform").font(.title2.weight(.semibold))
                Text(model.musicFormat(codec: "FLAC", bits: 24, rate: 48000, channels: 2)).monospacedDigit()
                MusicOutputRate(model: model, sourceRate: 48000)
                LabeledContent(model.t("Action"), value: model.t(model.settings.selectedProgram.label))
                LabeledContent(model.t("Playback duration"), value: Cycle.time(ceil(model.sessionDurationSeconds))).monospacedDigit()
                Divider()
                if model.settings.selectedProgram == .music {
                    Text(model.t("The selected arrangement repeats until the configured session ends."))
                } else {
                    Text(model.t("Music mode plays the preset alone. Full cycle uses it during the music step."))
                }
                Button(model.t("Use Music mode in Quick Play"), action: model.useMusicProgram).disabled(model.isLocked)
                Text(model.t("No audio files or downloads needed. Your music-source and preset choices are saved automatically."))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
