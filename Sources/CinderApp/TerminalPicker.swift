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

    func choose(_ title: String, labels: [String], selected: Int?, write: (String) -> Void) throws -> Int? {
        var size = winsize()
        var saved = termios()
        guard !labels.isEmpty, ioctl(descriptor, TIOCGWINSZ, &size) == 0,
              size.ws_col >= 32, size.ws_row >= 5, tcgetattr(descriptor, &saved) == 0 else { return nil }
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
        var moved = false
        let digitLimit = String(labels.count).count
        var digits = ""
        var redraw = false
        func line(_ text: String) {
            write("\r\u{1B}[2K" + clipped(text, columns: Int(size.ws_col)))
        }
        while true {
            if redraw { write("\u{1B}[\(rows + 1)A") }
            redraw = true
            let first = min(max(0, cursor - rows / 2), labels.count - rows)
            line("\(title)  \(cursor + 1)/\(labels.count)")
            for index in first..<(first + rows) {
                write("\n")
                let mark = index == cursor ? ">" : " "
                let saved = index == selected ? "*" : " "
                line("\(mark)\(saved) \(index + 1)  \(labels[index])")
            }
            write("\n")
            let hint = size.ws_col >= 53 ? "↑↓ Move  Space Pick  Number + Return  q Cancel" : "↑↓ Move  Space Pick  q Cancel"
            if digits.isEmpty {
                line(hint)
            } else if let number = Int(digits), (1...labels.count).contains(number) {
                line("Choose \(digits)  Return to confirm")
            } else {
                line("Enter a number from 1 to \(labels.count)")
            }
            fflush(nil)

            var key = try byte()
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
            case 106, 107: // j / k
                digits = ""
                cursor = (cursor + (key == 106 ? 1 : labels.count - 1)) % labels.count
                moved = true
            case 48...57:
                // Keep one excess digit so an oversized entry can never select its prefix.
                if digits == "0" { digits = "" }
                if digits.count <= digitLimit { digits += String(key - 48) }
            case 8, 127:
                if !digits.isEmpty { digits.removeLast() }
            case 32, 10, 13:
                if !digits.isEmpty {
                    if let number = Int(digits), (1...labels.count).contains(number) { return number - 1 }
                    digits = ""
                } else if key == 32 || moved || selected != nil {
                    return cursor
                }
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
