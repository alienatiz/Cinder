import SwiftUI
import CinderCore

struct SessionHistoryView: View {
    @ObservedObject var model: AppModel
    let openProfiles: () -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var showingLinks = false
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
                HStack {
                    TextField(model.t("Search output or result"), text: $query)
                        .onChange(of: query) { _, _ in page = 0; selectedID = nil }
                    if model.earphones.profiles.isEmpty {
                        Button(action: openProfiles) {
                            Label(model.t("Earphone profiles"), systemImage: "headphones")
                        }
                    } else {
                        Button { showingLinks = true } label: {
                            Label(model.t("Link sessions…"), systemImage: "link")
                        }
                        .disabled(!model.canChangeEarphones || model.musicTransport.busy)
                        .sheet(isPresented: $showingLinks) {
                            SessionLinksView(model: model, records: records, selected: selected)
                        }
                    }
                }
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

struct SessionLinksView: View {
    @ObservedObject var model: AppModel
    private let eligible: [SessionRecord]
    @Environment(\.dismiss) private var dismiss
    @State private var profileID: UUID?
    @State private var selection: Set<UUID>
    @State private var page = 0
    @State private var issue: String?
    private let pageSize = 5

    init(model: AppModel, records: [SessionRecord], selected: SessionRecord?) {
        self.model = model
        eligible = records.filter(\.canLinkEarphones)
        _profileID = State(initialValue: model.activeEarphone?.id ?? model.earphones.profiles.first?.id)
        if let selected, let index = eligible.firstIndex(where: { $0.id == selected.id }) {
            _selection = State(initialValue: [selected.id])
            _page = State(initialValue: index / pageSize)
        } else {
            _selection = State(initialValue: [])
        }
    }

    private var profile: EarphoneProfile? { model.earphones.profiles.first { $0.id == profileID } }
    private var chosen: [SessionRecord] { eligible.filter { selection.contains($0.id) } }
    private var pageCount: Int { max(1, (eligible.count + pageSize - 1) / pageSize) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(model.t("Link sessions"), systemImage: "headphones").font(.title2.weight(.semibold))
            Picker(model.t("Earphone profile"), selection: $profileID) {
                ForEach(model.earphones.profiles) { profile in
                    Text(profile.name).lineLimit(1).tag(Optional(profile.id))
                }
            }
            Text(model.t("Link sessions help")).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if eligible.isEmpty {
                ContentUnavailableView(model.t("No sessions to link."), systemImage: "link")
            } else {
                sessionRows
                HStack {
                    Button(model.t(selection.count == eligible.count ? "Deselect all" : "Select all")) {
                        selection = selection.count == eligible.count ? [] : Set(eligible.map(\.id))
                    }
                    Text(String(format: model.t("%d selected"), chosen.count)).foregroundStyle(.secondary)
                    Spacer()
                    if pageCount > 1 { PageControls(model: model, page: $page, count: pageCount) }
                }
            }
            Divider()
            if let profile {
                let seconds = chosen.reduce(0.0) { $0 + $1.signalSeconds }
                LabeledContent(model.t("Signal time"), value: "+" + Cycle.time(seconds))
                LabeledContent(model.t("New profile total"), value: Cycle.time(profile.signalSeconds + seconds))
                    .font(.headline)
            }
            if let issue { Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            HStack {
                Button(model.t("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(model.t("Link sessions")) {
                    guard let profile else { return }
                    do {
                        try model.linkSessions(chosen, to: profile)
                        dismiss()
                    } catch { issue = model.t(error.localizedDescription) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty || profile == nil || !model.canChangeEarphones || model.musicTransport.busy)
            }
        }
        .padding(24).frame(width: 570, height: 580).monospacedDigit()
        .onChange(of: model.isLocked) { _, locked in if locked { dismiss() } }
    }

    private var sessionRows: some View {
        PagedRows(page: $page, count: pageCount) { index in
            VStack(spacing: 0) {
                ForEach(eligible.dropFirst(index * pageSize).prefix(pageSize)) { record in
                    Toggle(isOn: Binding(
                        get: { selection.contains(record.id) },
                        set: { if $0 { selection.insert(record.id) } else { selection.remove(record.id) } }
                    )) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.outputName).lineLimit(1).truncationMode(.middle)
                                Text(model.sessionDate(record.startedAt, time: .standard))
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(model.t(record.outcome.label)).font(.callout).lineLimit(1)
                            Text(Cycle.time(record.signalSeconds)).fixedSize()
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .toggleStyle(.checkbox)
                    Divider()
                }
                Spacer(minLength: 0)
            }
        }
    }
}
