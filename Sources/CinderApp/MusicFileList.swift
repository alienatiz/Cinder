import SwiftUI
import CinderAudio
import CinderCore

extension AppModel {
    func musicFormat(codec: String, bits: UInt32, rate: Double, channels: UInt32) -> String {
        var parts = [String]()
        if !codec.isEmpty && codec != "Unknown" { parts.append(codec) }
        if bits > 0 { parts.append(String(format: t("%d-bit"), Int(bits))) }
        if rate.isFinite && rate > 0 { parts.append(Self.sampleRateText(rate)) }
        if channels > 0 { parts.append(String(format: t("%d ch"), Int(channels))) }
        return parts.joined(separator: "  ")
    }

    var musicOutputRate: Double? {
        guard device != nil else { return nil }
        if let renderSampleRate { return renderSampleRate }
        var music = settings
        music.program = .music
        return playbackRate(for: music)?.render ?? deviceRate
    }

    func conversionNote(from source: Double) -> String? {
        guard source.isFinite, source > 0, let target = musicOutputRate,
              PlaybackRate.native.contains(target), source != target else { return nil }
        return String(format: t("Resample to %@"), Self.sampleRateText(target))
    }
}

struct MusicOutputRate: View {
    @ObservedObject var model: AppModel
    var sourceRate: Double? = nil

    var body: some View {
        if let sourceRate, let note = model.conversionNote(from: sourceRate) {
            Label(note, systemImage: "arrow.right").monospacedDigit()
        } else if let rate = model.musicOutputRate {
            if PlaybackRate.native.contains(rate) {
                LabeledContent(model.t("Playback rate"), value: AppModel.sampleRateText(rate))
                    .monospacedDigit()
            } else {
                Label(model.t("Unsupported device rate"), systemImage: "exclamationmark.triangle")
            }
        } else {
            HStack {
                Text(model.t(model.device == nil ? "Select output to see conversion details." : "Rate unavailable"))
                    .font(.callout)
                Spacer()
                Button(model.t("Output")) { model.tab = 2 }
            }
        }
    }
}

struct MusicFileList: View {
    @ObservedObject var model: AppModel
    @State private var query = ""
    @State private var page = 0
    @State private var hoveredPath: String?
    @State private var comparing: MusicInspection?
    private var items: [MusicInspection] {
        model.musicInspection.filter { query.isEmpty || URL(fileURLWithPath: $0.path).lastPathComponent.localizedCaseInsensitiveContains(query) }
    }
    private var pageCount: Int { max(1, (items.count + 2) / 3) }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(model.t("Search music"), text: $query).onChange(of: query) { _, _ in page = 0 }
            PagedRows(page: $page, count: pageCount) { index in
                rows(on: index)
            }.frame(height: 250, alignment: .top)
            if pageCount > 1 { PageControls(model: model, page: $page, count: pageCount) }
        }
        .popover(item: $comparing) { track in
            VStack(alignment: .leading, spacing: 12) {
                Text(URL(fileURLWithPath: track.path).lastPathComponent).font(.headline).lineLimit(1)
                if let device = model.device {
                    Label(device.name, systemImage: "speaker.wave.2").lineLimit(1)
                } else {
                    Text(model.t("Select output to see conversion details."))
                }
                FormatComparison(model: model, source: track, output: model.physicalOutput)
            }.padding(20).frame(width: 550)
                .onAppear { model.refreshOutputInfo() }
                .onExitCommand { comparing = nil }
        }
    }

    private func rows(on index: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(items.dropFirst(index * 3).prefix(3))) { item in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        let selectable = !model.isLocked && (item.issue == nil || model.selectedMusic.contains(item.path))
                        Toggle(isOn: Binding(get: { model.selectedMusic.contains(item.path) },
                                             set: { model.selectMusic(item.path, included: $0) })) {
                            Text(URL(fileURLWithPath: item.path).lastPathComponent)
                                .lineLimit(1).truncationMode(.middle)
                                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .disabled(!selectable)
                        .padding(.horizontal, 4)
                        .background(Color.primary.opacity(selectable && hoveredPath == item.path ? 0.07 : 0),
                                    in: RoundedRectangle(cornerRadius: 7))
                        .onHover { inside in hoveredPath = inside ? item.path : nil }
                        .help(item.path)
                        Button { model.openPlayer(path: item.path) } label: {
                            Label(model.t("Music player"), systemImage: "play.circle").labelStyle(.iconOnly)
                        }.disabled(model.isLocked).help(model.t("Player tooltip"))
                        if item.issue == nil {
                            Button { comparing = item } label: {
                                Label(model.t("Compare formats"), systemImage: "arrow.left.arrow.right").labelStyle(.iconOnly)
                            }.help(model.t("Compare formats"))
                            let depth = item.bits == 0 ? "\n" + model.t("Bit depth unknown") : ""
                            InfoHint(summary: model.t("Music verification tooltip"), text: model.t("Music verification help") + depth,
                                     symbol: "checkmark.circle", label: model.t("Header and initial decode"), tint: .primary)
                        }
                        Button(model.t("Remove")) { model.replaceMusic(model.music.filter { $0 != item.path }) }.disabled(model.isLocked)
                    }
                    if let issue = item.issue {
                        HStack(spacing: 4) {
                            Label(model.t(issue), systemImage: "exclamationmark.triangle").lineLimit(1)
                            InfoHint(summary: model.t("Music issue tooltip"),
                                     text: model.t(issue) + (item.detail.isEmpty ? "" : "\n" + item.detail),
                                     label: model.t("Technical details"))
                        }
                        .font(.callout)
                    } else {
                        let format = model.musicFormat(codec: item.format, bits: item.bits, rate: item.sampleRate, channels: item.channels)
                        let note = model.conversionNote(from: item.sampleRate)
                        let summary = format + (note.map { "  →  " + $0 } ?? "")
                        HStack(alignment: .firstTextBaseline) {
                            Text(summary).lineLimit(2).help(summary)
                            Spacer()
                            Text(Cycle.time(item.seconds)).fixedSize()
                        }
                        .monospacedDigit().accessibilityElement(children: .combine)
                    }
                    Divider()
                }
            }
            if items.isEmpty { Text(model.t("No matching music.")).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }
    }
}
