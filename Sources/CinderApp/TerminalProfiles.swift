import Foundation
import CinderCore
import CinderStorage
import CinderPlatform

extension CinderEntry {
    static func manageIEM(_ args: [String], input: TerminalInput = TerminalInput(),
                          store: SettingsStore = SettingsStore(),
                          outputs: () throws -> [OutputDevice] = AudioDevices.outputs) throws {
        enum Action: String {
            case list, add, edit, delete, gain, select
        }
        guard var action = Action(rawValue: args.first ?? "list"), args.count <= 2, action != .select,
              action != .list || args.count <= 1 else {
            throw CinderError.audio("Usage: cinder iem list | add [NAME] | edit [NAME] | delete [NAME] | gain [NAME]")
        }
        func send(_ request: TerminalEarphones) throws -> String {
            try earphoneRequest(request, store: store, outputs: outputs)
        }
        let profiles = try JSONDecoder().decode([TerminalEarphones.Choice].self, from: Data(send(.list).utf8))
        var picked: TerminalEarphones.Choice?
        if args.isEmpty, input.picker != nil {
            let labels = profiles.map(\.description) + ["Add profile"]
            let row = try input.choice("Earphones", labels: labels, selected: profiles.firstIndex(where: \.selected))
            if row == profiles.count {
                action = .add
            } else {
                let profile = profiles[row]
                picked = profile
                let actions: [(String, Action)] = [
                    ("Use profile", .select), ("Edit profile", .edit),
                    ("Gain preset", .gain), ("Delete profile", .delete)
                ]
                let index = try input.choice(profile.name, labels: actions.map(\.0))
                action = actions[index].1
            }
        }
        if action == .list {
            if profiles.isEmpty { input.write("No profiles. Use cinder iem add to create one.\n") }
            for profile in profiles {
                input.write((profile.selected ? "* " : "  ") + profile.description + "\n")
            }
            return
        }
        let name = args.dropFirst().first
        if action == .add {
            let label = try name ?? input.ask("Earphone name (q to cancel)")
            let selection = TerminalEarphones.Selection(profile: profiles.first(where: \.selected))
            input.write(try send(.add(input.profileFields(name: label), selection: selection)) + "\n")
            return
        }
        let profile = try picked ?? input.earphone(profiles, name: name)
        if action == .select {
            try selectIEM(profile, previousID: profiles.first(where: \.selected)?.id, input: input, send: send)
            return
        }
        if action == .gain {
            let options = try JSONDecoder().decode(TerminalEarphones.GainOptions.self, from: Data(send(.presets).utf8))
            let change = try input.gainLink(profile, options: options)
            input.write(try send(change) + "\n")
            return
        }
        if action == .delete {
            input.write(profile.description + "\nSession history and gain presets will be kept.\n")
            let answer = try input.ask("Delete this profile, target and total? [y/N]")
            guard ["y", "yes"].contains(answer.lowercased()) else { throw CancellationError() }
            input.write(try send(.delete(profile)) + "\n")
            return
        }
        let label = try input.ask("Earphone name [\(profile.name)]")
        let fields = try input.profileFields(name: label.isEmpty ? profile.name : label, previous: profile)
        input.write(try send(.edit(profile, fields)) + "\n")
    }
}

extension TerminalInput {
    func earphone(_ profiles: [TerminalEarphones.Choice], name: String?) throws -> TerminalEarphones.Choice {
        guard !profiles.isEmpty else { throw CinderError.audio("Create a profile with cinder iem add first.") }
        if let name {
            guard let match = profiles.first(where: { $0.name == name }) else {
                throw CinderError.audio("Unknown profile. Run cinder iem list to see saved names.")
            }
            return match
        }
        let selected = profiles.firstIndex(where: \.selected)
        return try profiles[choice("Earphones", labels: profiles.map(\.description), selected: selected)]
    }

    func gainLink(_ profile: TerminalEarphones.Choice, options: TerminalEarphones.GainOptions) throws -> TerminalEarphones {
        let presets = options.library.presets
        var labels = presets.map { preset in
            "\(preset.name)  \(GainPolicy.display(preset.gainDB))  \(preset.outputName ?? "No output")"
        }
        let linked = presets.firstIndex { $0.id == profile.presetID }
        if profile.presetID != nil { labels.append("Unlink preset") }
        let create = labels.count
        labels.append("Create and link a new preset")
        let index = try choice("Gain preset for \(profile.name)", labels: labels, selected: linked)
        if index != create { return .link(profile, index < presets.count ? presets[index] : nil) }

        guard let source = options.source else {
            throw CinderError.audio("Choose a connected output with cinder set-dac first.")
        }
        let suggested = options.library.availableName(forEarphone: profile.name)
        let name = try ask("Preset name [\(suggested)]")
        let limit = min(profile.limit ?? GainPolicy.initial, GainPolicy.initial)
        let preferred = min(source.current, limit)
        let value = try ask("\(source.output.name)  Gain in dB (-60 to \(limit)) [\(preferred)]")
        guard let gain = value.isEmpty ? preferred : Double(value), (GainPolicy.minimum...limit).contains(gain) else {
            throw CinderError.audio("Enter a gain within the displayed range.")
        }
        return .create(profile, source, name.isEmpty ? suggested : name, gain)
    }

    func profileFields(name: String, previous: TerminalEarphones.Choice? = nil) throws -> TerminalEarphones.Fields {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard EarphoneProfile.validName(trimmed) else { throw CinderError.audio("Enter a name of 1–64 characters.") }
        let target = previous?.minutes ?? PlaybackPlan.targetMinutes
        let duration = try ask("Target in minutes or H:MM [\(target / 60):\(String(format: "%02d", target % 60))]")
        guard let minutes = duration.isEmpty ? target : TerminalQuick.duration(duration) else {
            throw CinderError.audio("Enter a target of 1 to 60000 minutes.")
        }
        let existing = previous?.limit.map { String($0) } ?? "none"
        let reply = try ask("Maximum app gain in dB (-60 to 0, none to clear) [\(existing)]")
        let limit: Double?
        if reply.isEmpty {
            limit = previous?.limit
        } else if reply.lowercased() == "none" {
            limit = nil
        } else {
            guard let value = Double(reply) else { throw CinderError.invalidGain }
            try GainPolicy.validate(value)
            limit = value
        }
        return .init(name: trimmed, minutes: minutes, limit: limit)
    }
}
