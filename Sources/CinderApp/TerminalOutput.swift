import Foundation
import CinderCore
import CinderPlatform
import CinderStorage

struct TerminalOutput: Codable, Equatable, Sendable {
    let id: UInt32
    let uid: String
    let name: String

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
            let matches = devices.filter { $0.name == name }
            guard matches.count == 1, let match = matches.first else {
                throw CinderError.audio("Use an exact, unique output name or run cinder set-dac to choose from the list.")
            }
            device = match
        } else {
            device = try input.output(devices, savedUID: saved)
        }
        let output = TerminalOutput(id: device.id, uid: device.uid, name: device.name)
        try output.validate(in: outputs())
        let name = try preferenceRequest(["_set-output", String(output.id), output.uid, output.name], store: store) {
            var ui = try store.loadUI() ?? UIPreferences(language: AppModel.preferredLanguage)
            ui.outputUID = output.uid
            try store.saveUI(ui)
            return output.name
        }
        input.write("Cinder output  \(TerminalPicker.singleLine(name))\n")
    }
}
