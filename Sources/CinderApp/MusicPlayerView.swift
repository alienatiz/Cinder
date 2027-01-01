import SwiftUI
import CinderCore

struct MusicPlayerView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var transport: MusicTransport
    @State private var page = 0

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Label(model.t("Music player"), systemImage: "music.note").font(.title2.bold())
                InfoHint(summary: model.t("Player tooltip"), text: model.t("Player help"))
                Spacer()
                Button { model.musicAdvanced = true } label: {
                    Label(model.t("Advanced"), systemImage: "slider.horizontal.3")
                }.controlSize(.large).help(model.t("Music setup hint"))
            }
            if model.burnInBusy {
                if model.libraryBusy {
                    ProgressView(model.t("Checking music…")).frame(maxHeight: .infinity)
                } else {
                    ContentUnavailableView(model.playbackStatus, systemImage: model.playbackSymbol,
                                           description: Text(model.t("Player unavailable")))
                }
            } else {
                player
                    .onAppear {
                        model.openPlayer()
                        page = transport.index / 7
                    }
                Divider()
                controls
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: transport.index) { _, value in page = value / 7 }
    }

    private var player: some View {
        HStack(alignment: .top, spacing: 16) {
            queue.frame(width: 360)
            VStack(spacing: 12) {
                HStack {
                    Picker(model.t("Output device"), selection: Binding(
                        get: { model.selectedUID }, set: { model.selectOutput($0) }
                    )) {
                        if model.device == nil { Text(model.t("Select output")).tag("") }
                        ForEach(model.devices) { Text($0.name).tag($0.uid) }
                    }.disabled(transport.active || transport.busy)
                    Button(action: model.refreshDevices) {
                        Label(model.t("Refresh"), systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                    }.help(model.t("Refresh"))
                }
                if let source = transport.source {
                    FormatComparison(model: model, source: source, output: model.physicalOutput)
                    if let rate = transport.outputRate {
                        LabeledContent(model.t("Engine output"), value: AppModel.sampleRateText(rate))
                            .monospacedDigit()
                    }
                } else if transport.busy {
                    ProgressView(model.t("Checking music…"))
                } else if transport.issue == nil {
                    ContentUnavailableView(model.t("Player files"), systemImage: "music.note.list",
                                           description: Text(model.t("Player support")))
                }
                if let problem = transport.issue ?? model.outputProblem {
                    Label(model.t(problem), systemImage: "exclamationmark.triangle")
                        .lineLimit(3).help(model.t(problem))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
        }.frame(maxHeight: .infinity, alignment: .top)
    }

    private var queue: some View {
        let pages = max(1, (transport.queue.count + 6) / 7)
        return Panel(title: model.t("Player files"), compact: true, accessory: {
            Button(action: transport.chooseTracks) {
                Label(model.t("Open tracks"), systemImage: "folder")
            }.disabled(transport.active || transport.busy)
        }) {
            if transport.queue.isEmpty {
                Text(model.t("Player support")).foregroundStyle(.secondary)
            } else {
                PagedRows(page: $page, count: pages) { index in
                    VStack(spacing: 4) {
                        ForEach(Array(transport.queue.indices.dropFirst(index * 7).prefix(7)), id: \.self) { i in
                            let selected = transport.index == i
                            let track = transport.queue[i]
                            Button { transport.select(i, autoplay: transport.playing) } label: {
                                HStack(spacing: 10) {
                                    if selected {
                                        Image(systemName: transport.playing ? "waveform" : "music.note").frame(width: 24)
                                    } else {
                                        Text(String(i + 1)).monospacedDigit().frame(width: 24)
                                    }
                                    Text(track.title).lineLimit(1).truncationMode(.middle)
                                }
                                .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
                                .padding(.horizontal, 6)
                                .background(Color.primary.opacity(selected ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 9))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .help(track.title)
                        }
                    }
                }.frame(height: 322)
                if pages > 1 { PageControls(model: model, page: $page, count: pages) }
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            MusicTimeline(model: model, transport: transport)
            HStack(spacing: 10) {
                Label(transport.title, systemImage: transport.playing ? "waveform" : "music.note")
                    .font(.headline).lineLimit(1).truncationMode(.middle).help(transport.title)
                    .frame(maxWidth: .infinity, alignment: .leading)
                MusicButtons(model: model, transport: transport, compact: false)
                PlayerGainControl(model: model, transport: transport)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }.controlSize(.large)
        }
    }
}

struct PlayerGainControl: View {
    @ObservedObject var model: AppModel
    @ObservedObject var transport: MusicTransport

    var body: some View {
        HStack(spacing: 8) {
            Text(model.t("Player gain")).fixedSize()
            step(-1)
            Slider(value: Binding(get: { transport.gain }, set: { transport.setGain($0) }),
                   in: GainPolicy.minimum...max(GainPolicy.minimum + 1, model.maximumAppGain), step: 1)
                .disabled(model.maximumAppGain == GainPolicy.minimum)
                .accessibilityLabel(model.t("Player gain"))
                .frame(minWidth: 64, maxWidth: 140)
            step(1)
            Text(GainPolicy.display(transport.gain)).monospacedDigit()
                .fixedSize().frame(minWidth: 65, alignment: .trailing)
        }
    }

    private func step(_ delta: Double) -> some View {
        let label = model.t("Player gain") + (delta < 0 ? " −1 dB" : " +1 dB")
        return Button { transport.setGain(transport.gain + delta) } label: {
            Image(systemName: delta < 0 ? "minus" : "plus").font(.body.weight(.semibold))
                .frame(width: 32, height: 30)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                .padding(4).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.disabled)
        .accessibilityLabel(label)
        .accessibilityValue(GainPolicy.display(transport.gain))
        .help(label)
        .disabled(delta < 0 ? transport.gain <= GainPolicy.minimum : transport.gain >= model.maximumAppGain)
        .padding(-4)
    }
}
