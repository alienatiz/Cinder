import Foundation
import CinderCore
import CinderPlatform
import CinderStorage

enum TerminalEarphones: Codable, Equatable, Sendable {
    case list
    case add(Fields, selection: Selection? = nil)
    case edit(Choice, Fields)
    case delete(Choice)
    case presets
    case create(Choice, GainSource, String, Double)
    case link(Choice, GainPreset?)
    case select(UUID, String, reviewed: Choice? = nil, previousID: UUID? = nil)
    case apply(Review)

    struct GainSource: Codable, Equatable, Sendable {
        let output: TerminalOutput
        let current: Double
    }

    struct GainOptions: Codable {
        let library: GainPresetLibrary
        let source: GainSource?
    }

    struct Fields: Codable, Equatable, Sendable {
        let name: String
        let minutes: Int
        let limit: Double?
    }

    // A missing snapshot identifies older clients. An empty snapshot means no profile was selected.
    struct Selection: Codable, Equatable, Sendable {
        let profile: Choice?
    }

    struct Choice: Codable, Equatable, Sendable {
        let id: UUID
        let name: String
        let selected: Bool
        let minutes: Int
        let limit: Double?
        let seconds: Double
        let presetID: String?
        var presetAvailable: Bool?

        init(_ profile: EarphoneProfile, selectedID: UUID?) {
            id = profile.id
            name = profile.name
            selected = id == selectedID
            minutes = profile.targetMinutes
            limit = profile.maximumGainDB
            seconds = profile.signalSeconds
            presetID = profile.gainPresetID
        }

        // Availability is a display hint. Keep the original ID for unlinking and stale edits.
        var snapshot: Self {
            var value = self
            value.presetAvailable = nil
            return value
        }

        var description: String {
            let target = Cycle.time(Double(minutes * 60))
            let gain = limit.map { "  Max \(GainPolicy.display($0))" } ?? ""
            let marker = presetAvailable.map { $0 ? "  [preset]" : "  [preset unavailable]" } ?? ""
            return "\(name)  \(Cycle.time(seconds)) / \(target)\(gain)\(marker)"
        }
    }

    struct Review: Codable, Equatable, Sendable {
        let id: UUID
        let name: String
        let limit: Double
        let current: Double
        let preset: GainPreset?
        let output: TerminalOutput?

        var proposed: Double? {
            guard let preset, output != nil else { return nil }
            let value = min(preset.gainDB, limit, GainPolicy.initial)
            return value == current ? nil : value
        }
    }

    var request: [String] {
        get throws { ["_earphones", try Self.encode(self)] }
    }

    private static func encode(_ value: some Encodable) throws -> String {
        String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
    }

    @MainActor func perform(store: SettingsStore, model: AppModel? = nil,
                            outputs: () throws -> [OutputDevice] = AudioDevices.outputs) throws -> String {
        let file = SessionHistoryStore(directory: store.directory)
        var history = try model?.sessionHistory ?? file.load()
        let library = history.earphones ?? EarphoneLibrary()

        typealias PresetChange = (original: GainPresetLibrary, updated: GainPresetLibrary)
        func persist(saving changes: PresetChange? = nil, _ edit: (inout EarphoneLibrary) throws -> Void) throws {
            if let model {
                try model.changeEarphones(saving: changes?.updated, waitForSave: true, edit)
            } else {
                var updated = library
                try edit(&updated)
                history.earphones = updated
                if let changes {
                    let writer = SessionHistoryWriter(directory: store.directory)
                    try writer.save(history, replacing: changes.original, with: changes.updated)
                } else {
                    try file.save(history)
                }
            }
        }

        func current(_ choice: Choice) throws -> EarphoneProfile {
            guard let profile = library.profiles.first(where: { $0.id == choice.id }),
                  Choice(profile, selectedID: library.selectedID) == choice.snapshot else {
                throw CinderError.audio("The profile changed. Review it again.")
            }
            return profile
        }

        func update(_ profile: EarphoneProfile, saving changes: PresetChange? = nil) throws {
            try persist(saving: changes) {
                try $0.save(profile)
                $0.selectedID = library.selectedID
            }
        }

        func presets() throws -> GainPresetLibrary {
            try model?.gainPresetLibrary ?? GainPresetStore(directory: store.directory).load()
        }

        func selectedOutput() throws -> TerminalOutput? {
            let uid = try model?.selectedUID ?? store.loadUI()?.outputUID
            guard let uid, !uid.isEmpty else { return nil }
            let devices = try model?.devices ?? outputs()
            guard let device = try TerminalInput.savedOutput(in: devices, uid: uid) else { return nil }
            return TerminalOutput(id: device.id, uid: device.uid, name: device.name)
        }

        func source() throws -> GainSource? {
            guard let output = try selectedOutput() else { return nil }
            let settings = try model?.settings ?? store.load()
            return GainSource(output: output, current: settings.gainDB)
        }

        // Rebuild the offer from the owner's current settings, including after a prompt.
        let id: UUID
        let name: String
        switch self {
        case .list:
            let linked = library.profiles.contains { $0.gainPresetID != nil }
            let available = linked ? Set((try? presets().presets.map(\.id)) ?? []) : []
            return try Self.encode(library.profiles.map { profile in
                var choice = Choice(profile, selectedID: library.selectedID)
                choice.presetAvailable = profile.gainPresetID.map(available.contains)
                return choice
            })
        case .add(let fields, let selection):
            if let selection, selection.profile?.snapshot != library.selected.map({ Choice($0, selectedID: $0.id) }) {
                throw CinderError.audio("The selected earphones changed. Review the selection before adding a profile.")
            }
            let settings = try model?.settings ?? store.load()
            var profile = EarphoneProfile(name: fields.name, targetMinutes: fields.minutes, settings: settings)
            profile.maximumGainDB = fields.limit
            try persist { try $0.save(profile) }
            return "Selected  \(profile.name)"
        case .edit(let choice, let fields):
            var profile = try current(choice)
            profile.name = fields.name
            profile.targetMinutes = fields.minutes
            profile.maximumGainDB = fields.limit
            try update(profile)
            return "Updated  \(profile.name)"
        case .delete(let choice):
            let profile = try current(choice)
            try persist { $0.remove(profile.id) }
            return "Deleted  \(profile.name)"
        case .presets:
            return try Self.encode(GainOptions(library: presets(), source: source()))
        case .create(let choice, let reviewed, let label, let gain):
            var profile = try current(choice)
            guard try source() == reviewed else { throw CinderError.deviceChanged }
            let limit = min(profile.maximumGainDB ?? GainPolicy.initial, GainPolicy.initial)
            guard (GainPolicy.minimum...limit).contains(gain) else { throw CinderError.invalidGain }
            let preset = GainPreset(name: label, gainDB: gain, outputUID: reviewed.output.uid,
                                    outputName: reviewed.output.name)
            profile.gainPresetID = preset.id
            let original = try presets()
            try update(profile, saving: (original, original.adding(preset)))
            return "Linked \(preset.name) to \(profile.name). Use cinder set-iem to review and apply the gain."
        case .link(let choice, let preset):
            var profile = try current(choice)
            if let preset, try !presets().presets.contains(preset) {
                throw CinderError.audio("The gain preset changed. Review it again.")
            }
            profile.gainPresetID = preset?.id
            try update(profile)
            guard let preset else { return "Unlinked gain preset from \(profile.name)." }
            return "Linked \(preset.name) to \(profile.name). Use cinder set-iem to review and apply the gain."
        case .select(let selected, let label, let reviewed, let previousID):
            if let reviewed {
                guard library.selectedID == previousID, reviewed.id == selected else {
                    throw CinderError.audio("The selected earphones changed. Run cinder set-iem again.")
                }
                _ = try current(reviewed)
            }
            (id, name) = (selected, label)
        case .apply(let review): (id, name) = (review.id, review.name)
        }
        guard let profile = library.profiles.first(where: { $0.id == id && $0.name == name }) else {
            throw CinderError.audio("The profile changed. Run cinder set-iem again.")
        }
        let settings = try model?.settings ?? store.load()
        let limit = profile.maximumGainDB ?? GainPolicy.maximum
        var preset: GainPreset?
        var output: TerminalOutput?
        if let key = profile.gainPresetID {
            preset = try presets().presets.first { $0.id == key }
            output = try selectedOutput()
        }
        let review = Review(id: id, name: name, limit: limit, current: min(settings.gainDB, limit),
                            preset: preset, output: output)
        if case .apply(let consent) = self {
            guard library.selectedID == id, consent == review, let gain = review.proposed else {
                throw CinderError.audio("The profile, gain or output changed. Review the preset again.")
            }
            var saved = try store.load()
            saved.gainDB = gain
            try store.save(saved)
            model?.setGain(gain)
            model?.gainPresetSelection = review.preset?.id ?? ""
            return GainPolicy.display(gain)
        }

        try persist { $0.selectedID = id }
        return try Self.encode(review)
    }
}

extension CinderEntry {
    static func earphoneRequest(_ request: TerminalEarphones, store: SettingsStore,
                                outputs: () throws -> [OutputDevice]) throws -> String {
        try preferenceRequest(request.request, store: store) {
            try request.perform(store: store, outputs: outputs)
        }
    }

    static func setIEM(_ args: [String], input: TerminalInput = TerminalInput(),
                       store: SettingsStore = SettingsStore(),
                       outputs: () throws -> [OutputDevice] = AudioDevices.outputs) throws {
        guard args.count <= 1, args.first != "" else { throw CinderError.audio("Usage: cinder set-iem [NAME]") }
        func send(_ request: TerminalEarphones) throws -> String {
            try earphoneRequest(request, store: store, outputs: outputs)
        }
        let profiles = try JSONDecoder().decode([TerminalEarphones.Choice].self, from: Data(send(.list).utf8))
        let profile = try input.earphone(profiles, name: args.first)
        try selectIEM(profile, previousID: profiles.first(where: \.selected)?.id, input: input, send: send)
    }

    static func selectIEM(_ profile: TerminalEarphones.Choice, previousID: UUID?, input: TerminalInput,
                          send: (TerminalEarphones) throws -> String) throws {
        let result = try send(.select(profile.id, profile.name, reviewed: profile, previousID: previousID))
        let review = try JSONDecoder().decode(TerminalEarphones.Review.self, from: Data(result.utf8))
        input.write("Earphones  \(review.name)  App gain  \(GainPolicy.display(review.current))\n")
        guard let preset = review.preset else {
            if profile.presetID != nil { input.write("Linked gain preset unavailable.\n") }
            return
        }
        guard let output = review.output else {
            input.write("Choose an output with cinder set-dac before applying the preset.\n")
            return
        }
        if preset.gainDB > min(review.limit, GainPolicy.initial) {
            input.write("Terminal and earphone limit  \(GainPolicy.display(min(review.limit, GainPolicy.initial)))\n")
        }
        guard let gain = review.proposed else { return }
        if preset.outputUID != output.uid {
            input.write("Different output. Preset saved for \(TerminalPicker.singleLine(preset.outputName ?? "an unknown output")).\n")
        }
        input.write("Preset  \(preset.name)  \(GainPolicy.display(preset.gainDB))  Output  \(TerminalPicker.singleLine(output.name))\n")
        let question = "Apply and save \(GainPolicy.display(gain)) for burn-in? [y/N]"
        guard let answer = try? input.ask(question), ["y", "yes"].contains(answer.lowercased()) else { return }
        input.write("App gain  \(try send(.apply(review)))\n")
    }
}
