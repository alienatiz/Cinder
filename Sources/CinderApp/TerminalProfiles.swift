import Foundation
import CinderCore
import CinderStorage
import CinderPlatform

extension CinderEntry {
    static func manageIEM(_ args: [String], input: TerminalInput = TerminalInput(),
                          store: SettingsStore = SettingsStore(),
                          outputs: () throws -> [OutputDevice] = AudioDevices.outputs) throws {
        let action = args.first ?? "list"
        guard args.count <= 2, ["list", "add"].contains(action),
              action != "list" || args.count <= 1 else {
            throw CinderError.audio("Usage: cinder iem list | add [NAME]")
        }
        func send(_ request: TerminalEarphones) throws -> String {
            try earphoneRequest(request, store: store, outputs: outputs)
        }
        let profiles = try JSONDecoder().decode([TerminalEarphones.Choice].self, from: Data(send(.list).utf8))
        if action == "list" {
            if profiles.isEmpty { input.write("No profiles. Use cinder iem add to create one.\n") }
            for profile in profiles {
                input.write((profile.selected ? "* " : "  ") + profile.description + "\n")
            }
            return
        }
        let name = try args.dropFirst().first ?? input.ask("Earphone name (q to cancel)")
        let fields = try input.profileFields(name: name)
        input.write(try send(.add(fields)) + "\n")
    }
}

extension TerminalInput {
    func profileFields(name: String) throws -> TerminalEarphones.Fields {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard EarphoneProfile.validName(trimmed) else { throw CinderError.audio("Enter a name of 1–64 characters.") }
        let target = PlaybackPlan.targetMinutes
        let duration = try ask("Target in minutes or H:MM [\(target / 60):00]")
        guard let minutes = duration.isEmpty ? target : TerminalQuick.duration(duration) else {
            throw CinderError.audio("Enter a target of 1 to 60000 minutes.")
        }
        let reply = try ask("Maximum app gain in dB (-60 to 0) [none]")
        let limit: Double?
        if reply.isEmpty || reply.lowercased() == "none" {
            limit = nil
        } else {
            guard let value = Double(reply) else { throw CinderError.invalidGain }
            try GainPolicy.validate(value)
            limit = value
        }
        return .init(name: trimmed, minutes: minutes, limit: limit)
    }
}
