import XCTest
import CinderCore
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

    @MainActor func testHelpMatchesInstalledEdition() {
        let help = CinderEntry.usage(interactive: false)
        #if CINDER_CLI_ONLY
        XCTAssertFalse(help.contains("cinder ui"))
        XCTAssertFalse(help.contains("open the app"))
        XCTAssertThrowsError(try CinderEntry.terminal(["ui"]))
        XCTAssertThrowsError(try CinderEntry.terminal(["compact"]))
        #else
        XCTAssertTrue(help.contains("cinder ui"))
        XCTAssertTrue(help.contains("open the app"))
        #endif
    }

    @MainActor func testHelpIsHandledBeforeNamedActionsInBothEditions() throws {
        let common = ["cli", "devices", "set-dac", "set-iem", "iem", "iem list", "iem add",
                      "iem edit", "iem delete", "iem gain", "update", "quickset", "run",
                      "history", "history list", "history link", "history unlink",
                      "status", "start", "pause", "resume", "stop"]
        #if CINDER_CLI_ONLY
        let topics = common
        XCTAssertThrowsError(try CinderEntry.help(["ui", "--help"], interactive: false))
        #else
        let topics = common + ["ui", "compact", "hide"]
        #endif
        for topic in topics {
            let args = topic.components(separatedBy: " ")
            let help = try XCTUnwrap(CinderEntry.help(["help"] + args, interactive: false))
            XCTAssertTrue(help.contains("cinder " + topic), topic)
            XCTAssertEqual(try CinderEntry.help(args + ["--help"], interactive: false), help)
            XCTAssertEqual(try CinderEntry.help(args + ["-h"], interactive: false), help)
            XCTAssertNotNil(try CinderEntry.help(args + ["--help"], interactive: true))
            XCTAssertNil(try CinderEntry.help(args, interactive: false))
        }
        for args in [["help", ""], ["help", "unknown"], ["help", "iem", "bad"], ["help", "schedule"], ["stop", "all", "-h"]] {
            XCTAssertThrowsError(try CinderEntry.help(args, interactive: false))
        }
        XCTAssertNil(try CinderEntry.help(["iem", "add", "Help"], interactive: false))
    }

    @MainActor func testPreviewLabelFollowsInstalledBuildForBothHelpFormats() {
        let beta = Identity.releaseChannel == "beta"
        XCTAssertEqual(TerminalPrompt.isPreview, beta)
        for interactive in [false, true] {
            let help = CinderEntry.usage(interactive: interactive)
            XCTAssertEqual(help.hasPrefix("[Preview]"), beta)
            XCTAssertTrue(help.contains("quickset"))
            XCTAssertTrue(help.contains("set-dac"))
            XCTAssertTrue(help.contains("iem list"))
            XCTAssertFalse(help.contains("schedule"))
        }
    }

    @MainActor func testQuicksetInShellAndInteractiveHelp() {
        XCTAssertTrue(CinderEntry.usage(interactive: false).contains("\ncinder quickset "))
        XCTAssertTrue(CinderEntry.usage(interactive: true).contains("\nquickset "))
        XCTAssertThrowsError(try CinderEntry.terminal(["quickset", "extra"]))
        XCTAssertThrowsError(try CinderEntry.terminal(["quick-plan"])) { error in
            XCTAssertTrue(error.localizedDescription.contains("quickset"))
        }
    }

    @MainActor func testPromptAcceptsPastedShellCommandsAndKeepsArgumentsLiteral() {
        var lines = ["  cinder quickset ", "quickset", "Cinder set-dac 'cinder DAC'",
                     "cinder iem add cinder", "cinder cli", "cinder exit", "stop"].makeIterator()
        var commands: [[String]] = []
        TerminalPrompt.run(read: { lines.next() }, write: { _ in }) { commands.append($0) }
        XCTAssertEqual(commands, [["quickset"], ["quickset"], ["set-dac", "cinder DAC"],
                                  ["iem", "add", "cinder"]])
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
