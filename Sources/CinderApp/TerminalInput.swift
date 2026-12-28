import Foundation
import CinderCore
import CinderPlatform

struct TerminalInput {
    var read: () -> String? = { readLine() }
    var write: (String) -> Void = { print($0, terminator: "") }

    func ask(_ question: String) throws -> String {
        write(question + " ")
        fflush(nil)
        guard let line = read() else { throw CancellationError() }
        let value = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if ["q", "quit", "cancel"].contains(value.lowercased()) { throw CancellationError() }
        return value
    }

    func choice(_ title: String, labels: [String], selected: Int? = nil) throws -> Int {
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

    func output(_ devices: [OutputDevice], savedUID: String?) throws -> OutputDevice {
        guard !devices.isEmpty else { throw CinderError.noDevice }
        let labels = devices.map { device in
            let duplicate = devices.filter { $0.name == device.name }.count > 1
            return "\(device.name)  \(device.connectionLabel)" + (duplicate ? "  \(device.uid)" : "")
        }
        let selected = try Self.savedOutput(in: devices, uid: savedUID).flatMap { devices.firstIndex(of: $0) }
        return try devices[choice("Output", labels: labels, selected: selected)]
    }
}
