import XCTest
@testable import CinderApp

final class TerminalPromptTests: XCTestCase {
    func testQuotedNamesAndLiteralPunctuation() throws {
        XCTAssertEqual(try TerminalPrompt.arguments(#"start --device "Kim's USB DAC""#),
                       ["start", "--device", "Kim's USB DAC"])
        XCTAssertEqual(try TerminalPrompt.arguments("  start  --device '$HOME; echo 1' "),
                       ["start", "--device", "$HOME; echo 1"])
        XCTAssertThrowsError(try TerminalPrompt.arguments("start --device 'DAC"))
        XCTAssertThrowsError(try TerminalControl(TerminalPrompt.arguments("start --device ''")))
    }

    @MainActor func testQuicksetInShellAndInteractiveHelp() {
        XCTAssertTrue(CinderEntry.usage(interactive: false).contains("\ncinder quickset "))
        XCTAssertTrue(CinderEntry.usage(interactive: true).contains("\nquickset "))
        XCTAssertThrowsError(try CinderEntry.terminal(["quickset", "extra"]))
        XCTAssertThrowsError(try CinderEntry.terminal(["quick-plan"])) { error in
            XCTAssertTrue(error.localizedDescription.contains("quickset"))
        }
    }

    @MainActor func testInteractiveExitAndErrorsDoNotEndPlayback() {
        var input = ["  ", "cli", "start --device 'unclosed", "bad", "ui output", "status", "exit", "stop"].makeIterator()
        var commands: [TerminalControl] = []
        var output = ""
        TerminalPrompt.run(read: { input.next() }, write: { output += $0 }) {
            commands.append(try TerminalControl($0))
        }
        XCTAssertEqual(commands, [.window(.output), .status])
        XCTAssertTrue(output.contains("Close the quoted name"))
        XCTAssertTrue(output.contains("Invalid command"))
        XCTAssertTrue(output.contains("cinder> "))
        XCTAssertTrue(output.contains(TerminalPrompt.notice))
        XCTAssertTrue(CinderEntry.usage(interactive: false).hasPrefix(TerminalPrompt.notice))
        XCTAssertFalse(TerminalPrompt.notice.contains("[WIP]"))
        TerminalPrompt.run(read: { nil }, write: { _ in }) { _ in XCTFail("End of input sent a command") }
        XCTAssertTrue(CinderEntry.usage(interactive: false).contains("cinder cli"))
        XCTAssertTrue(CinderEntry.usage(interactive: true).contains("exit"))
    }
}
