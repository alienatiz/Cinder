import SwiftUI
import CinderCore

extension PlaybackEvent {
    var position: String {
        Cycle.time(seconds) + String(format: ".%03d", Int(seconds * 1000) % 1000)
    }
    var detail: String {
        guard let sampleRate else { return "" }
        let delta = switch kind {
        case .timeline: String(format: "%+.3g ms", milliseconds)
        case .delay: String(format: "%.1f ms", milliseconds)
        case .silence: "≥50 ms"
        case .listener: ""
        }
        return delta + String(format: " (%g kHz)", sampleRate / 1000)
    }
}

extension AppModel {
    func diagnosticDetail(_ event: PlaybackEvent) -> String {
        guard event.kind == .listener, let stage = event.stage, Cycle.names.indices.contains(stage) else {
            return event.detail
        }
        return t(Cycle.names[stage]) + event.detail
    }

    func diagnosticSummary(_ log: PlaybackDiagnostics) -> [String] {
        var lines = [t("Detected") + " \(log.detected), " + t("Listener marks") + " \(log.marks)"]
        if log.startSeconds > 0 { lines.append(t("Monitoring from") + " " + Cycle.time(log.startSeconds)) }
        if log.overflow > 0 { lines.append(t("Events lost before logging") + " \(log.overflow)") }
        if log.recent.count < log.detected + log.marks { lines.append(t("Showing the last 8 events.")) }
        return lines
    }
}

struct DiagnosticsButton: View {
    @ObservedObject var model: AppModel
    let record: SessionRecord
    @State private var showing = false

    var body: some View {
        if let log = record.diagnostics {
            Button { showing = true } label: {
                Label(model.t("Playback diagnostics"), systemImage: "waveform.path.ecg")
                if log.detected + log.marks > 0 { Text("\(log.detected + log.marks)").monospacedDigit() }
            }
            .fixedSize()
            .popover(isPresented: $showing) {
                PlaybackDiagnosticsView(model: model, record: record)
            }
            .onChange(of: record.id) { _, _ in showing = false }
        }
    }
}

struct PlaybackDiagnosticsView: View {
    @ObservedObject var model: AppModel
    let record: SessionRecord

    var body: some View {
        let current = model.sessionRecorder?.record
        let live = current?.id == record.id
        let log = live ? current?.diagnostics : record.diagnostics
        if let log {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(model.t("Playback diagnostics"), systemImage: "waveform.path.ecg")
                        .font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if live {
                        Button { model.markPlaybackGap(for: record.id) } label: {
                            Label(model.t("Mark a gap"), systemImage: "flag")
                        }.disabled(model.state != .playing).help(model.t("Mark a gap") + " (⌥⌘G)")
                    }
                }
                Text(model.diagnosticSummary(log).joined(separator: "\n")).font(.callout)
                Divider()
                if log.recent.isEmpty {
                    Text(model.t("No events recorded.")).foregroundStyle(.secondary)
                } else {
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                        ForEach(log.recent.indices.reversed(), id: \.self) { index in
                            let event = log.recent[index]
                            GridRow {
                                Text(event.position)
                                Text(model.t(event.kind.label))
                                Text(model.diagnosticDetail(event)).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                            }.accessibilityElement(children: .combine)
                        }
                    }.font(.callout).textSelection(.enabled)
                }
                Divider()
                Text(model.t("Diagnostic details")).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .monospacedDigit().padding(20).frame(width: 458)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}
