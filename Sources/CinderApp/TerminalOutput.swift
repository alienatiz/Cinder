import Foundation
import CinderCore
import CinderPlatform
import CinderStorage

struct TerminalOutput: Codable, Equatable, Sendable {
    let id: UInt32
    let uid: String
    let name: String

    static func snapshot(_ device: OutputDevice) -> Self {
        Self(id: device.id, uid: device.uid, name: device.name)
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
    static func setDAC(_ args: [String], input: TerminalInput = TerminalInput(),
                       store: SettingsStore = SettingsStore(),
                       outputs: () throws -> [OutputDevice] = AudioDevices.outputs) throws {
        guard args.count <= 1, args.first != "" else { throw CinderError.audio("Usage: cinder set-dac [NAME]") }
        let saved = try preferenceRequest(["_saved-output"], store: store) {
            try store.loadUI()?.outputUID ?? ""
        }
        let devices = try outputs()
        let device: OutputDevice
        if let name = args.first {
            device = try TerminalInput.namedOutput(name, in: devices)
        } else {
            device = try input.output(devices, savedUID: saved)
        }
        let output = TerminalOutput(id: device.id, uid: device.uid, name: device.name)
        try output.validate(in: outputs())
        _ = try preferenceRequest(["_set-output", String(output.id), output.uid, output.name], store: store) {
            var ui = try store.loadUI() ?? UIPreferences(language: AppModel.preferredLanguage)
            ui.outputUID = output.uid
            try store.saveUI(ui)
            return output.name
        }
        input.write("Cinder output  \(TerminalInput.confirmedName(device, among: devices))\n")
    }
}
