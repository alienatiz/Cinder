import SwiftUI
import CinderCore

struct SessionResultView: View {
    @ObservedObject var model: AppModel
    let record: SessionRecord
    var compact = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.cinderTheme) private var theme

    private var symbol: String {
        switch record.outcome {
        case .completed: "checkmark.circle.fill"
        case .stopped: "stop.circle"
        default: "exclamationmark.triangle"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 14) {
            HStack {
                Label(model.t(record.goalDuration != nil && record.outcome == .completed ? "Target reached" : record.outcome.label), systemImage: symbol)
                    .font(compact ? .headline : .title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { model.finishedSession = nil } label: {
                    Label(model.t("Dismiss"), systemImage: "xmark.circle.fill")
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }.labelStyle(.iconOnly).buttonStyle(.plain).help(model.t("Dismiss"))
            }
            if let name = record.earphoneName {
                Label(name, systemImage: "headphones")
                    .font(.callout).lineLimit(1).truncationMode(.middle).help(name)
            }
            Text(record.outputName)
                .help(model.t(record.settings.selectedProgram.label))
                .accessibilityHint(Text(model.t(record.settings.selectedProgram.label)))
                .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                .help(record.outputName)
            if compact {
                row("Signal time", record.signalSeconds)
                row("Rest time", record.cycleRestSeconds + record.betweenRestSeconds)
            } else {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.t("Signal time")).font(.headline)
                    Text(Cycle.time(record.signalSeconds))
                        .font(.system(size: 36, weight: .semibold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(theme.map { Color(hex: $0.colors["accent"]!) } ?? .ember(for: scheme))
                }.accessibilityElement(children: .combine)
                row("Cycle rests", record.cycleRestSeconds)
                if record.plannedSessions > 1 { row("Between sessions", record.betweenRestSeconds) }
                row("Paused time", record.pausedSeconds)
                Text(String(format: model.t("%d of %d sessions completed"), record.completedSessions, record.plannedSessions))
                    .font(.callout).foregroundStyle(.secondary)
                Divider()
                HStack {
                    ResumeSessionButton(model: model, record: record)
                    DiagnosticsButton(model: model, record: record)
                }
                HStack {
                    Button { model.copySessionSummary(record) } label: {
                        Label(model.t("Copy summary"), systemImage: "doc.on.doc")
                    }
                    Button(model.t("Export summary…")) { model.exportSessionSummary(record) }
                }
                if let issue = model.historyError {
                    Label(issue, systemImage: "exclamationmark.triangle").font(.callout)
                }
            }
        }
        .padding(compact ? 12 : 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: compact ? 12 : 18))
    }

    private func row(_ key: String, _ seconds: Double) -> some View {
        HStack {
            Text(model.t(key)).foregroundStyle(.secondary)
            Spacer()
            Text(Cycle.time(seconds)).monospacedDigit()
        }.accessibilityElement(children: .combine)
    }
}
