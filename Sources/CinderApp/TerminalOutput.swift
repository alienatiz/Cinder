import Foundation
import CinderCore
import CinderPlatform
import CinderStorage

struct TerminalOutput: Codable, Equatable, Sendable {
    struct Options: Codable {
        let uid: String
        let outputs: [TerminalOutput]?
        var checksSelection: Bool?
    }

    let id: UInt32
    let uid: String
    let name: String

    static func snapshot(_ device: OutputDevice) -> Self {
        Self(id: device.id, uid: device.uid, name: device.name)
    }

    static func checkSelection(_ current: String, expected: String?) throws {
        if let expected, current != expected {
            throw CinderError.audio("The selected output changed. Run cinder set-dac again.")
        }
    }

    // Core Audio can assign different object IDs to the CLI and the running app.
    func forOwner(_ outputs: [Self]?) throws -> Self {
        guard let outputs else { return self }
        let matches = outputs.filter { $0.uid == uid }
        guard !uid.isEmpty, matches.count == 1, let output = matches.first, output.name == name else {
            throw CinderError.deviceChanged
        }
        return output
    }

    func validate(in devices: [OutputDevice]) throws {
        guard !uid.isEmpty, devices.filter({ $0.uid == uid }).count == 1,
              devices.contains(where: { $0.uid == uid && $0.id == id && $0.name == name }) else {
            throw CinderError.deviceChanged
        }
    }
}

extension CinderEntry {
    private static func outputOptions(store: SettingsStore) throws -> TerminalOutput.Options {
        let port = store.directory.appendingPathComponent("Terminal")
        do {
            if let reply = try TerminalPort.sendIfRunning(["_saved-output", "devices"], directory: port) {
                let options = try JSONDecoder().decode(TerminalOutput.Options.self, from: Data(reply.utf8))
                guard options.outputs != nil else { throw CinderError.deviceChanged }
                return options
            }
        } catch CinderError.audio("Invalid command. See Cinder --help.") {
            // Earlier betas only return the saved UID.
        }
        var closed = false
        let uid = try preferenceRequest(["_saved-output"], store: store) {
            closed = true
            return try store.loadUI()?.outputUID ?? ""
        }
        return TerminalOutput.Options(uid: uid, outputs: nil, checksSelection: closed)
    }

    static func setDAC(_ args: [String], input: TerminalInput = TerminalInput(),
                       store: SettingsStore = SettingsStore(),
                       outputs: () throws -> [OutputDevice] = AudioDevices.outputs) throws {
        guard args.count <= 1, args.first != "" else { throw CinderError.audio("Usage: cinder set-dac [NAME]") }
        let saved = try outputOptions(store: store)
        let devices = try outputs()
        let device: OutputDevice
        if let name = args.first {
            device = try TerminalInput.namedOutput(name, in: devices)
        } else {
            device = try input.output(devices, savedUID: saved.uid)
        }
        let local = TerminalOutput.snapshot(device)
        try local.validate(in: outputs())
        let output = try local.forOwner(saved.outputs)
        var request = ["_set-output", String(output.id), output.uid, output.name]
        if saved.checksSelection == true { request.append(saved.uid) }
        _ = try preferenceRequest(request, store: store) {
            guard saved.outputs == nil else { throw CinderError.deviceChanged }
            var ui = try store.loadUI() ?? UIPreferences(language: AppModel.preferredLanguage)
            try TerminalOutput.checkSelection(ui.outputUID, expected: saved.uid)
            ui.outputUID = output.uid
            try store.saveUI(ui)
            return output.name
        }
        input.write("Cinder output  \(TerminalInput.confirmedName(device, among: devices))\n")
    }
}
