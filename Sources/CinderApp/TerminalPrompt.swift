import CinderCore
import Foundation

enum TerminalPrompt {
    static let isPreview = Identity.releaseChannel == "beta"
    static let notice = isPreview
        ? "[Preview] Cinder CLI commands may change before official support."
        : "Official CLI support is planned for a future release."

    // Split quoted device names without expanding variables or invoking a shell.
    static func arguments(_ line: String) throws -> [String] {
        var words: [String] = []
        var word = ""
        var quote: Character?
        var started = false
        for character in line {
            if let delimiter = quote {
                if character == delimiter { quote = nil }
                else { word.append(character) }
            } else if character == "\"" || character == "'" {
                quote = character
                started = true
            } else if character.isWhitespace {
                if started { words.append(word); word = ""; started = false }
            } else {
                started = true
                word.append(character)
            }
        }
        guard quote == nil else { throw CinderError.audio("Close the quoted name and try again.") }
        if started { words.append(word) }
        return words
    }

    @MainActor static func run(read: () -> String? = { readLine() },
                               write: (String) -> Void = { print($0, terminator: "") },
                               execute: ([String]) throws -> Void) {
        write("Cinder \(Identity.displayVersion)\n\(notice)\n")
        write("quickset  Set up burn-in    status  Playback    help  Commands    exit  Leave\n")
        while true {
            write("cinder> ")
            fflush(nil)
            guard let line = read() else { write("\n"); return }
            do {
                var args = try arguments(line)
                if args.first?.lowercased() == "cinder" { args.removeFirst() }
                switch args {
                case []: continue
                case ["exit"], ["quit"]: return
                case ["cli"]: write("Already in the Cinder prompt. Type help for commands.\n")
                default: try execute(args)
                }
            } catch is CancellationError {
                write("Cancelled.\n")
            } catch {
                write(error.localizedDescription + "\n")
            }
        }
    }
}
