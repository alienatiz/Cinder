import CinderCore
import CinderStorage
import Foundation

enum TerminalHistory: Codable, Equatable, Sendable {
    case list

    // Only send the columns needed in the terminal, never the playback settings or diagnostics.
    struct Row: Codable {
        let id: UUID
        let startedAt: Date
        let signal: Double
        let outcome: SessionOutcome
        let output: String
        let profileID: UUID?
        let profileName: String?

        init(_ record: SessionRecord) {
            id = record.id
            startedAt = record.startedAt
            signal = record.signalSeconds
            outcome = record.outcome
            output = record.outputName
            profileID = record.earphoneID
            profileName = record.earphoneName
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
        let history = try model?.sessionHistory ?? file.load()
        let rows = history.records.map(Row.init)
        return String(decoding: try JSONEncoder().encode(rows), as: UTF8.self)
    }
}

extension CinderEntry {
    static func manageHistory(_ args: [String], input: TerminalInput = TerminalInput(),
                              store: SettingsStore = SettingsStore()) throws {
        guard args.isEmpty || args == ["list"] else {
            throw CinderError.audio("Usage: cinder history [list]")
        }
        let reply = try preferenceRequest(["_history"], store: store) {
            try TerminalHistory.list.perform(store: store)
        }
        let rows = try JSONDecoder().decode([TerminalHistory.Row].self, from: Data(reply.utf8))
        guard !rows.isEmpty else {
            input.write("No burn-in sessions recorded.\n")
            return
        }
        input.write("Started  Signal time  Result  Output  Earphones\n")
        for (index, row) in rows.enumerated() {
            let name = row.profileName.map(TerminalPicker.singleLine) ?? "Unlinked"
            input.write("\(index + 1)  \(row.label)  \(name)\n")
        }
    }
}
