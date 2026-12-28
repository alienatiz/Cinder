import SwiftUI
import CinderCore

struct SessionHistoryView: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var page = 0
    @State private var query = ""
    @State private var selectedID: UUID?
    private let pageSize = 3
    private var records: [SessionRecord] {
        model.sessionHistory.records.filter {
            query.isEmpty || $0.outputName.localizedCaseInsensitiveContains(query) ||
            $0.earphoneName?.localizedCaseInsensitiveContains(query) == true ||
            model.t($0.outcome.label).localizedCaseInsensitiveContains(query)
        }
    }
    private var pageCount: Int { max(1, (records.count + pageSize - 1) / pageSize) }
    private var pageRecords: [SessionRecord] { Array(records.dropFirst(min(page, pageCount - 1) * pageSize).prefix(pageSize)) }
    private var selected: SessionRecord? {
        records.first { $0.id == selectedID } ?? pageRecords.first
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(model.t("Session history")).font(.title2)
                Spacer()
                Text(model.t("Recorded signal time") + " " + Cycle.time(model.sessionHistory.records.reduce(0) { $0 + $1.signalSeconds })).monospacedDigit()
            }
            Text(model.t("The latest 500 runs stay on this Mac. Interrupted runs keep their last checkpoint; reopening never starts playback."))
                .font(.callout).foregroundStyle(.secondary)
            if let issue = model.historyError { Text(issue).foregroundStyle(.orange) }
            if !model.sessionHistory.records.isEmpty {
                TextField(model.t("Search output or result"), text: $query)
                    .onChange(of: query) { _, _ in page = 0; selectedID = nil }
            }
            if records.isEmpty {
                ContentUnavailableView(model.t(query.isEmpty ? "No sessions recorded yet." : "No matching sessions."),
                                       systemImage: query.isEmpty ? "clock.arrow.circlepath" : "magnifyingglass")
            } else {
                recordDetails
            }
        }
    }

    private var recordDetails: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                PagedRows(page: $page, count: pageCount) { index in
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(records.dropFirst(index * pageSize).prefix(pageSize)) { record in
                            Button { selectedID = record.id } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(record.earphoneName ?? record.outputName).font(.headline).lineLimit(1)
                                    Text(model.sessionDate(record.startedAt))
                                    Text(model.t(record.outcome.label) + " " + Cycle.time(record.signalSeconds)).font(.callout)
                                }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
                                    .background(selected?.id == record.id ? Color.playbackAccent(model.customTheme, scheme).opacity(0.15) : Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .onChange(of: page) { _, _ in selectedID = nil }
                if pageCount > 1 {
                    PageControls(model: model, page: $page, count: pageCount)
                }
            }.frame(width: 270)
            if let record = selected {
                Panel(title: model.t(record.outcome.label), compact: true) {
                    Text(model.sessionSummary(record, includeDiagnostics: false)).font(.system(size: 12)).textSelection(.enabled)
                    HStack {
                        ResumeSessionButton(model: model, record: record)
                        DiagnosticsButton(model: model, record: record)
                    }
                    HStack {
                        Button(model.t("Copy summary")) { model.copySessionSummary(record) }
                        Button(model.t("Export summary…")) { model.exportSessionSummary(record) }
                    }
                }
            } else { Spacer() }
        }.frame(maxHeight: .infinity, alignment: .top)
    }
}
