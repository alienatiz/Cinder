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

    func multipleChoice(_ title: String, labels: [String]) throws -> Set<Int> {
        guard !labels.isEmpty else { throw CancellationError() }
        let title = TerminalPicker.singleLine(title)
        let labels = labels.map(TerminalPicker.singleLine)
        if let result = try picker?.chooseRows(title, labels: labels, multiple: true, write: write) {
            return result
        }
        write(title + "\n")
        for (index, label) in labels.enumerated() { write("  \(index + 1)  \(label)\n") }
        while true {
            let reply = try ask("Choose numbers separated by spaces or commas, all, or q to cancel")
            if reply.lowercased() == "all" { return Set(labels.indices) }
            let parts = reply.split { $0 == "," || $0.isWhitespace }
            let numbers = parts.compactMap { Int($0) }
            if !numbers.isEmpty, numbers.count == parts.count,
               numbers.allSatisfy({ (1...labels.count).contains($0) }) {
                return Set(numbers.map { $0 - 1 })
            }
            write("Enter one or more listed numbers.\n")
        }
    }

    static func savedOutput(in devices: [OutputDevice], uid: String?) throws -> OutputDevice? {
        guard let uid, !uid.isEmpty else { return nil }
        let matches = devices.filter { $0.uid == uid }
        guard matches.count <= 1 else { throw CinderError.deviceChanged }
        return matches.first
    }

    static func namedOutput(_ name: String, in devices: [OutputDevice]) throws -> OutputDevice {
        let label = TerminalPicker.singleLine(name)
        let matches = devices.filter { TerminalPicker.singleLine($0.name) == label }
        guard matches.count == 1, let match = matches.first, match.name == name,
              let device = try savedOutput(in: devices, uid: match.uid) else {
            throw CinderError.audio("Use an exact, unique name from cinder devices or choose from the list with cinder set-dac.")
        }
        return device
    }

    static func confirmedName(_ device: OutputDevice, among devices: [OutputDevice]) -> String {
        let name = TerminalPicker.singleLine(device.name)
        let duplicate = devices.contains { $0.id != device.id && TerminalPicker.singleLine($0.name) == name }
        return duplicate ? "#\(device.id)  \(name)" : name
    }

    static func outputLabels(_ devices: [OutputDevice], forMenu: Bool) throws -> [String] {
        guard !devices.isEmpty else { throw CinderError.audio("No connected audio outputs found.") }
        let names = devices.map { TerminalPicker.singleLine($0.name) }
        let groups = Dictionary(grouping: names, by: { $0 })
        return zip(devices, names).map { device, name in
            let duplicate = (groups[name]?.count ?? 0) > 1
            if forMenu {
                let label = "\(name)  \(device.connectionLabel)"
                return duplicate ? "#\(device.id)  \(label)  \(TerminalPicker.singleLine(device.uid))" : label
            }
            let row = "\(name)\t\(device.connectionLabel)"
            return duplicate ? "\(row)\t#\(device.id)" : row
        }
    }

    func output(_ devices: [OutputDevice], savedUID: String?) throws -> OutputDevice {
        let labels = try Self.outputLabels(devices, forMenu: true)
        let selected = try Self.savedOutput(in: devices, uid: savedUID).flatMap { devices.firstIndex(of: $0) }
        let device = try devices[choice("Output", labels: labels, selected: selected)]
        guard try Self.savedOutput(in: devices, uid: device.uid) != nil else { throw CinderError.deviceChanged }
        return device
    }
}
