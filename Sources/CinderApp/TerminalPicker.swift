import Darwin
import Foundation

struct TerminalPicker {
    let descriptor: Int32

    static var interactive: Self? {
        guard isatty(STDIN_FILENO) == 1, isatty(STDOUT_FILENO) == 1,
              let term = ProcessInfo.processInfo.environment["TERM"], !term.isEmpty, term != "dumb" else { return nil }
        return Self(descriptor: STDIN_FILENO)
    }

    static func singleLine(_ text: String) -> String {
        text.components(separatedBy: .controlCharacters.union(.newlines)).joined(separator: " ")
    }

    // Leave a column free so a long output name cannot wrap into the next row.
    private func clipped(_ text: String, columns: Int) -> String {
        var width = 0
        var result = ""
        for character in text {
            for scalar in character.unicodeScalars {
                let cells = Int(wcwidth(wchar_t(scalar.value)))
                width += cells < 0 ? 2 : cells
            }
            if width > columns - 2 { return result + "…" }
            result.append(character)
        }
        return result
    }

    private func rowLabels(_ labels: [String], columns: Int) -> [String]? {
        // Reserve space for the cursor, selection mark, row number and padding.
        let available = columns - 8 - String(labels.count).count
        let groups = Dictionary(grouping: labels.indices) { clipped(labels[$0], columns: available) }
        var result = labels
        for group in groups.values where group.count > 1 {
            // A shared filename can push the distinguishing folder off the right edge.
            let common = group.dropFirst().reduce(labels[group[0]]) { $0.commonPrefix(with: labels[$1]) }
            let context = common.suffix(7)
            for index in group {
                result[index] = "…" + context + labels[index].dropFirst(common.count)
            }
        }
        // Use the numbered prompt if even the shortened rows would be ambiguous.
        guard Set(result.map { clipped($0, columns: available) }).count == labels.count else { return nil }
        return result
    }

    func choose(_ title: String, labels: [String], selected: Int?, write: (String) -> Void) throws -> Int? {
        try chooseRows(title, labels: labels, selected: selected, multiple: false, write: write)?.first
    }

    func chooseRows(_ title: String, labels: [String], selected: Int? = nil, multiple: Bool,
                    write: (String) -> Void) throws -> Set<Int>? {
        var size = winsize()
        var saved = termios()
        guard !labels.isEmpty, ioctl(descriptor, TIOCGWINSZ, &size) == 0,
              size.ws_col >= 32, size.ws_row >= 5, tcgetattr(descriptor, &saved) == 0 else { return nil }
        // Multi-select keeps the original row numbers and shows a full review before saving.
        guard let visibleLabels = multiple ? labels : rowLabels(labels, columns: Int(size.ws_col)) else { return nil }
        var mode = saved
        mode.c_lflag &= ~tcflag_t(ICANON | ECHO | ISIG | IEXTEN)
        withUnsafeMutableBytes(of: &mode.c_cc) {
            $0[Int(VMIN)] = 1
            $0[Int(VTIME)] = 0
        }
        guard tcsetattr(descriptor, TCSANOW, &mode) == 0 else { return nil }
        defer {
            while tcsetattr(descriptor, TCSANOW, &saved) != 0 && errno == EINTR {}
            write("\n")
            fflush(nil)
        }

        let rows = min(labels.count, Int(size.ws_row) - 3, 10)
        var cursor = selected ?? 0
        var marked = Set([selected].compactMap { $0 })
        let styled = ProcessInfo.processInfo.environment["NO_COLOR"] == nil
        let digitLimit = String(labels.count).count
        let hints = multiple ? [
            "↑↓ Move  Space Toggle  a All/Clear  Enter Review  q Cancel",
            "↑↓ Space Toggle  a All  Enter Review  q Cancel"
        ] : [
            "↑↓ Move  Space Select  Enter Confirm  Number + Enter  q Cancel",
            "↑↓ Move  Space Select  Enter Confirm  q Cancel"
        ]
        let hint = hints.first { clipped($0, columns: Int(size.ws_col)) == $0 } ?? "↑↓ Space Select Enter OK q"
        var digits = ""
        var needsSelection = false
        var redraw = false
        func line(_ text: String, emphasis: Bool = false) {
            let label = clipped(text, columns: Int(size.ws_col))
            write("\r\u{1B}[2K" + (styled && emphasis ? "\u{1B}[1m\(label)\u{1B}[0m" : label))
        }
        func confirm(_ summary: String) -> Set<Int> {
            // Leave one line per completed step in the terminal history.
            for _ in 0...rows { write("\r\u{1B}[2K\u{1B}[1A") }
            line("\(title)  \(summary)")
            return marked
        }
        while true {
            if redraw { write("\u{1B}[\(rows + 1)A") }
            redraw = true
            let first = min(max(0, cursor - rows / 2), labels.count - rows)
            var selection = ""
            if multiple {
                selection = "  ● \(marked.count)"
            } else if let index = marked.first, !(first..<(first + rows)).contains(index) {
                selection = "  ● \(index + 1)"
            }
            line("\(title)  \(cursor + 1)/\(labels.count)\(selection)", emphasis: true)
            for index in first..<(first + rows) {
                write("\n")
                let pointer = index == cursor ? "›" : " "
                let mark = marked.contains(index) ? "●" : "○"
                line("\(pointer) \(mark) \(index + 1)  \(visibleLabels[index])", emphasis: index == cursor)
            }
            write("\n")
            if needsSelection {
                line("Press Space to select a row")
            } else if digits.isEmpty {
                line(hint)
            } else if let number = Int(digits), (1...labels.count).contains(number) {
                line(multiple ? "\(digits)  Space Toggle" : "\(digits)  Space Select  Enter OK")
            } else {
                line("Enter a number from 1 to \(labels.count)")
            }
            fflush(nil)

            var key = try byte()
            needsSelection = false
            if key == 27 {
                let prefix = try byte(afterEscape: true)
                guard prefix == 91 || prefix == 79 else { throw CancellationError() }
                switch try byte(afterEscape: true) {
                case 65: key = 107
                case 66: key = 106
                default: throw CancellationError()
                }
            }
            switch key {
            case 3, 4, 26, 81, 113: throw CancellationError() // Control-C/D/Z, Q, q
            case 97 where multiple: // a
                digits = ""
                marked = marked.count == labels.count ? [] : Set(labels.indices)
            case 106, 107: // j / k
                digits = ""
                cursor = (cursor + (key == 106 ? 1 : labels.count - 1)) % labels.count
            case 48...57:
                // Keep one excess digit so an oversized entry can never select its prefix.
                if digits == "0" { digits = "" }
                if digits.count <= digitLimit { digits += String(key - 48) }
            case 8, 127:
                if !digits.isEmpty { digits.removeLast() }
            case 32, 10, 13:
                let numbered = !digits.isEmpty
                if numbered {
                    let number = Int(digits)
                    digits = ""
                    guard let number, (1...labels.count).contains(number) else { continue }
                    cursor = number - 1
                }
                if key == 32 || numbered {
                    if multiple {
                        if !marked.insert(cursor).inserted { marked.remove(cursor) }
                    } else {
                        marked = [cursor]
                    }
                }
                guard key != 32 else { continue }
                guard let first = marked.first else { needsSelection = true; continue }
                return confirm(multiple ? "\(marked.count) selected" : visibleLabels[first])
            default: continue
            }
        }
    }

    private func byte(afterEscape: Bool = false) throws -> UInt8 {
        if afterEscape {
            var event = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&event, 1, 150) > 0 else { throw CancellationError() }
        }
        var key: UInt8 = 0
        guard Darwin.read(descriptor, &key, 1) == 1 else { throw CancellationError() }
        return key
    }
}
