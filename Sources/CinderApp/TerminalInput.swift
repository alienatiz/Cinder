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

    func output(_ devices: [OutputDevice], savedUID: String?) throws -> OutputDevice {
        guard !devices.isEmpty else { throw CinderError.noDevice }
        let labels = devices.map { device in
            let duplicate = devices.filter { $0.name == device.name }.count > 1
            return "\(device.name)  \(device.connectionLabel)" + (duplicate ? "  \(device.uid)" : "")
        }
        let selected = devices.firstIndex { !$0.uid.isEmpty && $0.uid == savedUID }
        return try devices[choice("Output", labels: labels, selected: selected)]
    }
}
