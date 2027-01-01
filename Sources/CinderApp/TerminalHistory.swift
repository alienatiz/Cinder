import CinderCore
import CinderStorage
import CryptoKit
import Foundation

enum TerminalHistory: Codable, Equatable, Sendable {
    case list, options, link(Selection)

    struct Selection: Codable, Equatable, Sendable {
        let revision: Data
        let profile: UUID
        let indices: [Int]
    }

    var request: [String] {
        get throws { ["_history", String(decoding: try JSONEncoder().encode(self), as: UTF8.self)] }
    }

    struct Snapshot: Codable {
        let rows: [Row]
        let profiles: [TerminalEarphones.Choice]
        let revision: Data

        init(_ history: SessionHistory) throws {
            rows = history.records.map(Row.init)
            let library = history.earphones ?? EarphoneLibrary()
            profiles = library.profiles.map { .init($0, selectedID: library.selectedID) }
            // At 500 records, UUIDs alone would exceed the 4096-byte command limit.
            // Bind the compact indices to the exact ordered rows and profiles reviewed.
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            var digest = SHA256()
            digest.update(data: try encoder.encode(rows))
            digest.update(data: try encoder.encode(profiles))
            revision = Data(digest.finalize())
        }

        func records(for selection: Selection, in history: SessionHistory) throws -> [SessionRecord] {
            let indices = selection.indices
            guard revision == selection.revision, !indices.isEmpty, indices.count <= rows.count,
                  indices == Set(indices).sorted(), indices.allSatisfy(rows.indices.contains) else {
                throw CinderError.audio("History or profiles changed. Review your selection again.")
            }
            return indices.map { history.records[$0] }
        }
    }

    // Only send the columns needed in the terminal, never the playback settings or diagnostics.
    struct Row: Codable {
        let id: UUID
        let startedAt: Date
        let signal: Double
        let outcome: SessionOutcome
        let output: String
        let profileID: UUID?
        let profileName: String?
        let canLink: Bool

        init(_ record: SessionRecord) {
            id = record.id
            startedAt = record.startedAt
            signal = record.signalSeconds
            outcome = record.outcome
            output = record.outputName
            profileID = record.earphoneID
            profileName = record.earphoneName
            canLink = record.canLinkEarphones
        }

        var label: String {
            let date = startedAt.formatted(.dateTime.year().month(.twoDigits).day().hour().minute().second())
            return "\(date)  \(Cycle.time(signal))  \(outcome.label)  \(TerminalPicker.singleLine(output))"
        }
    }

    @MainActor func perform(store: SettingsStore, model: AppModel? = nil) throws -> String {
        if let model, !model.historyWritable {
            throw CinderError.audio(model.historyError ?? "Session history is unavailable.")
        }
        let file = SessionHistoryStore(directory: store.directory)
        if self != .list { try model?.requireIdleForPreferences() }
        var history = try model?.sessionHistory ?? file.load()
        let current = try Snapshot(history)
        switch self {
        case .list, .options:
            return String(decoding: try JSONEncoder().encode(current), as: UTF8.self)
        case .link(let selection):
            let records = try current.records(for: selection, in: history)
            guard let profile = history.earphones?.profiles.first(where: { $0.id == selection.profile }) else {
                throw CinderError.audio("The profile changed. Review it again.")
            }
            if let model {
                try model.linkSessions(records, to: profile)
            } else {
                try history.linkSessions(Set(records.map(\.id)), to: profile.id)
                try file.save(history)
            }
            return "Linked \(records.count) to \(profile.name)."
        }
    }
}

extension CinderEntry {
    static func manageHistory(_ args: [String], input: TerminalInput = TerminalInput(),
                              store: SettingsStore = SettingsStore()) throws {
        func send(_ request: TerminalHistory) throws -> String {
            try preferenceRequest(request.request, store: store) {
                try request.perform(store: store)
            }
        }
        let action: String
        if args.isEmpty, input.picker != nil {
            let index = try input.choice("History", labels: ["List sessions", "Link sessions"])
            action = ["list", "link"][index]
        } else {
            action = args.first ?? "list"
        }
        guard (action == "list" && args.count <= 1) || (action == "link" && args.count <= 2) else {
            throw CinderError.audio("Usage: cinder history [list | link [NAME]]")
        }
        let reply = try send(action == "list" ? .list : .options)
        let snapshot = try JSONDecoder().decode(TerminalHistory.Snapshot.self, from: Data(reply.utf8))
        let rows = snapshot.rows
        guard !rows.isEmpty else {
            input.write("No burn-in sessions recorded.\n")
            return
        }
        if action == "list" {
            input.write("Started  Signal time  Result  Output  Earphones\n")
            for (index, row) in rows.enumerated() {
                let name = row.profileName.map(TerminalPicker.singleLine) ?? "Unlinked"
                input.write("\(index + 1)  \(row.label)  \(name)\n")
            }
            return
        }
        let eligible = rows.indices.filter { rows[$0].canLink }
        guard !eligible.isEmpty else {
            input.write("No unlinked sessions with recorded signal time.\n")
            return
        }
        let profile = try input.earphone(snapshot.profiles, name: args.dropFirst().first)
        let marked = try input.multipleChoice("Link", labels: eligible.map { rows[$0].label })
        let indices = marked.sorted().map { eligible[$0] }
        let seconds = indices.reduce(0.0) { $0 + rows[$1].signal }
        for index in indices { input.write("  \(rows[index].label)\n") }
        input.write("\(profile.name)  \(indices.count) selected  Signal time +\(Cycle.time(seconds))\n")
        input.write("New total  \(Cycle.time(profile.seconds + seconds))\n")
        if input.picker != nil {
            guard try input.choice("Save", labels: ["Link sessions", "Cancel"]) == 0 else { throw CancellationError() }
        } else {
            let answer = try input.ask("Link sessions? [y/N]")
            guard ["y", "yes"].contains(answer.lowercased()) else { throw CancellationError() }
        }
        let selection = TerminalHistory.Selection(revision: snapshot.revision, profile: profile.id, indices: indices)
        input.write(try send(.link(selection)) + "\n")
    }
}
