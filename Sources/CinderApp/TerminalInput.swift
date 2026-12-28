import Foundation
import CinderCore
import CinderPlatform

struct TerminalInput {
    let read: () -> String?
    let write: (String) -> Void
    let picker: TerminalPicker?

    init() {
        self.init(read: { readLine() }, write: { print($0, terminator: "") }, picker: .interactive)
    }

    init(read: @escaping () -> String?, write: @escaping (String) -> Void, picker: TerminalPicker? = nil) {
        self.read = read
        self.write = write
        self.picker = picker
    }

    func ask(_ question: String) throws -> String {
        write(TerminalPicker.singleLine(question) + " ")
        fflush(nil)
        guard let line = read() else { throw CancellationError() }
        let value = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if ["q", "quit", "cancel"].contains(value.lowercased()) { throw CancellationError() }
        return value
    }

    func choice(_ title: String, labels: [String], selected: Int? = nil) throws -> Int {
        let title = TerminalPicker.singleLine(title)
        let labels = labels.map(TerminalPicker.singleLine)
        if let result = try picker?.choose(title, labels: labels, selected: selected, write: write) {
            return result
        }
        write(title + " (q to cancel)\n")
        for (index, label) in labels.enumerated() {
            write("  \(index + 1)  \(label)" + (index == selected ? " [saved]" : "") + "\n")
        }
        while true {
            let reply = try ask(selected.map { "Choose [\($0 + 1)]" } ?? "Choose")
            if reply.isEmpty, let selected { return selected }
            if let value = Int(reply), value > 0, value <= labels.count { return value - 1 }
            write("Enter a listed number.\n")
        }
    }

    static func savedOutput(in devices: [OutputDevice], uid: String?) throws -> OutputDevice? {
        guard let uid, !uid.isEmpty else { return nil }
        let matches = devices.filter { $0.uid == uid }
        guard matches.count <= 1 else { throw CinderError.deviceChanged }
        return matches.first
    }

    static func namedOutput(_ name: String, in devices: [OutputDevice]) throws -> OutputDevice {
        let matches = devices.filter { $0.name == name }
        guard matches.count == 1, let match = matches.first,
              let device = try savedOutput(in: devices, uid: match.uid) else {
            throw CinderError.audio("Use an exact, unique name from cinder devices or choose from the list with cinder set-dac.")
        }
        return device
    }

    func output(_ devices: [OutputDevice], savedUID: String?) throws -> OutputDevice {
        guard !devices.isEmpty else { throw CinderError.noDevice }
        let labels = devices.map { device in
            let duplicate = devices.filter { $0.name == device.name }.count > 1
            let prefix = duplicate ? "#\(device.id)  " : ""
            return "\(prefix)\(device.name)  \(device.connectionLabel)" + (duplicate ? "  \(device.uid)" : "")
        }
        let selected = try Self.savedOutput(in: devices, uid: savedUID).flatMap { devices.firstIndex(of: $0) }
        let device = try devices[choice("Output", labels: labels, selected: selected)]
        guard try Self.savedOutput(in: devices, uid: device.uid) != nil else { throw CinderError.deviceChanged }
        return device
    }
}
