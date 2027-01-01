import Darwin
import XCTest
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class TerminalPickerTests: XCTestCase {
    private let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    private let first = OutputDevice(id: 1, uid: "a", name: "USB DAC", transport: 0)
    private let second = OutputDevice(id: 2, uid: "b", name: "USB DAC", transport: 0)

    override func tearDown() {
        try? FileManager.default.removeItem(at: store.directory)
        super.tearDown()
    }

    // Send keys only after the chooser enters character mode. Never use the user's terminal.
    @MainActor private func withKeys(_ keys: String, columns: UInt16 = 72, replies: [String] = ["2"],
                                     run: (TerminalInput) throws -> Void) throws -> String {
        var master: Int32 = -1
        var slave: Int32 = -1
        var size = winsize(ws_row: 8, ws_col: columns, ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&master, &slave, nil, nil, &size) == 0 else { throw POSIXError(.EIO) }
        defer { close(master); close(slave) }
        var original = termios()
        XCTAssertEqual(tcgetattr(slave, &original), 0)
        let flags = fcntl(slave, F_GETFL)
        XCTAssertEqual(fcntl(slave, F_SETFL, flags | O_NONBLOCK), 0)
        defer {
            var restored = termios()
            XCTAssertEqual(tcgetattr(slave, &restored), 0)
            // Darwin sets PENDIN when canonical mode resumes. Verify the next line too.
            let modes = ~tcflag_t(PENDIN)
            XCTAssertEqual(restored.c_lflag & modes, original.c_lflag & modes)
            let next = Array("help\n".utf8)
            XCTAssertEqual(next.withUnsafeBytes { Darwin.write(master, $0.baseAddress, $0.count) }, next.count)
            var received = [UInt8](repeating: 0, count: 16)
            let count = received.withUnsafeMutableBytes { Darwin.read(slave, $0.baseAddress, $0.count) }
            XCTAssertEqual(count, next.count)
            XCTAssertEqual(Array(received.prefix(next.count)), next)
            XCTAssertEqual(withUnsafeBytes(of: restored.c_cc) { Array($0) },
                           withUnsafeBytes(of: original.c_cc) { Array($0) })
        }
        var text = ""
        var lines = replies.makeIterator()
        let input = TerminalInput(read: { lines.next() }, write: { output in
            if text.isEmpty {
                let data = Array(keys.utf8)
                XCTAssertEqual(data.withUnsafeBytes { Darwin.write(master, $0.baseAddress, $0.count) }, data.count)
            }
            text += output
        }, picker: TerminalPicker(descriptor: slave))
        try run(input)
        return text
    }

    @MainActor func testOnlyEnterConfirmsTheMarkedRow() throws {
        let rows = ["First", "Second", "Third"]
        let text = try withKeys("\rj k\r") { input in
            XCTAssertEqual(try input.choice("Output", labels: rows), 1)
        }
        XCTAssertTrue(text.contains("Space Select"))
        XCTAssertTrue(text.contains("Enter Confirm"))
        XCTAssertTrue(text.contains("Press Space to select a row"))
        XCTAssertTrue(text.contains("● 2  Second"))
        XCTAssertTrue(text.hasSuffix("Output  Second\n"))
        _ = try withKeys(" j \r") { input in
            XCTAssertEqual(try input.choice("Output", labels: rows), 1)
        }
        _ = try withKeys("2 j\r", columns: 32) { input in
            XCTAssertEqual(try input.choice("Output", labels: rows), 1)
        }
        _ = try withKeys("\r") { input in
            XCTAssertEqual(try input.choice("Output", labels: rows, selected: 2), 2)
        }
    }

    @MainActor func testMultipleSelectionKeepsMarksAcrossRowsAndRestoresTerminalOnCancel() throws {
        let labels = (1...12).map { "Run \($0)" }
        let text = try withKeys("\r \u{1b}[B \u{1b}[A \u{1b}[A \r") { input in
            XCTAssertEqual(try input.multipleChoice("Runs", labels: labels), [1, 11])
        }
        XCTAssertTrue(text.contains("Press Space to select a row"))
        XCTAssertTrue(text.contains("Space Toggle"))
        XCTAssertTrue(text.hasSuffix("Runs  2 selected\n"))
        _ = try withKeys("aa\r12 \r") { input in
            XCTAssertEqual(try input.multipleChoice("Runs", labels: labels), [11])
        }
        _ = try withKeys("a \r") { input in
            XCTAssertEqual(try input.multipleChoice("Runs", labels: labels), Set(1..<12))
        }
        for key in ["q", "\u{3}", "\u{1B}"] {
            XCTAssertThrowsError(try withKeys(" j " + key) { input in
                _ = try input.multipleChoice("Runs", labels: labels)
            }) { XCTAssertTrue($0 is CancellationError) }
        }
    }

    @MainActor func testMultipleChoiceRejectsPartialNumberListsAndDeduplicates() throws {
        let text = try withKeys("", columns: 20, replies: ["1, 0", "1 bad", "3", "2 2,1"]) { input in
            XCTAssertEqual(try input.multipleChoice("Runs", labels: ["One", "Two"]), [0, 1])
        }
        XCTAssertEqual(text.components(separatedBy: "Enter one or more").count, 4)
        XCTAssertFalse(text.contains("\u{1b}"))
        _ = try withKeys("", columns: 20, replies: ["all"]) { input in
            XCTAssertEqual(try input.multipleChoice("Runs", labels: ["One", "Two"]), [0, 1])
        }
    }

    @MainActor func testHistoryMenuLinksMultipleSessionsOnlyAfterReview() throws {
        let file = SessionHistoryStore(directory: store.directory)
        var history = SessionHistory()
        let profile = EarphoneProfile(name: "Studio", targetMinutes: 60, settings: SessionSettings())
        history.earphones = EarphoneLibrary()
        try history.earphones?.save(profile)
        for index in 1...3 {
            let start = Date(timeIntervalSince1970: Double(index))
            var row = SessionRecord(startedAt: start, outputName: "DAC", settings: SessionSettings())
            row.elapsedSeconds = 120
            row.signalSeconds = 90
            row.endedAt = start.addingTimeInterval(120)
            row.outcome = .stopped
            history.upsert(row)
        }
        try file.save(history)
        let keys = "\u{1b}[B \r\r \u{1b}[B\u{1b}[B \r"
        XCTAssertThrowsError(try withKeys(keys + "q") { input in
            try CinderEntry.manageHistory([], input: input, store: store)
        })
        XCTAssertEqual(try file.load(), history)
        let text = try withKeys(keys + " \r") { input in
            try CinderEntry.manageHistory([], input: input, store: store)
        }
        XCTAssertTrue(text.contains("2 selected"))
        XCTAssertTrue(text.contains("New total  00:03:00"))
        XCTAssertEqual(try file.load().records.map(\.earphoneID), [profile.id, nil, profile.id])
        let removed = try withKeys("k \r \r \u{1b}[B \r \r") { input in
            try CinderEntry.manageHistory([], input: input, store: store)
        }
        XCTAssertTrue(removed.contains("Signal time −00:03:00"))
        XCTAssertTrue(removed.contains("New total  00:00:00"))
        XCTAssertEqual(try file.load(), history)
    }

    @MainActor func testDownSpaceEnterSavesTheRightUIDAndStartsAtSavedRowNextTime() throws {
        let text = try withKeys("\u{1B}[B \r") { input in
            try CinderEntry.setDAC([], input: input, store: store) { [first, second] }
        }
        XCTAssertTrue(text.contains("Space Select"))
        XCTAssertTrue(text.contains("#1  USB DAC"))
        XCTAssertTrue(text.contains("› ● 2  #2  USB DAC"))
        XCTAssertEqual(try store.loadUI()?.outputUID, second.uid)
        let next = try withKeys("\u{1B}[A \r") { input in
            try CinderEntry.setDAC([], input: input, store: store) { [first, second] }
        }
        XCTAssertTrue(next.contains("› ● 2"))
        XCTAssertEqual(try store.loadUI()?.outputUID, first.uid)
    }

    @MainActor func testCancellationAndDisconnectDoNotChangeSavedDevice() throws {
        try store.saveUI(UIPreferences(outputUID: first.uid))
        for key in ["q", "\u{3}", "\u{4}", "\u{1B}"] {
            XCTAssertThrowsError(try withKeys("j " + key) { input in
                try CinderEntry.setDAC([], input: input, store: store) { [first, second] }
            }) { XCTAssertTrue($0 is CancellationError) }
        }
        var lists = [[first, second], [first]].makeIterator()
        XCTAssertThrowsError(try withKeys("j \r") { input in
            try CinderEntry.setDAC([], input: input, store: store) { lists.next()! }
        })
        XCTAssertEqual(try store.loadUI()?.outputUID, first.uid)
    }

    @MainActor func testEarphoneMenuAddsSelectsEditsLinksAndConfirmsDeletion() throws {
        let history = SessionHistoryStore(directory: store.directory)
        let preset = GainPreset(name: "Quiet", gainDB: -50)
        try GainPresetStore(directory: store.directory).save(GainPresetLibrary().adding(preset))
        @MainActor @discardableResult func menu(_ keys: String, _ lines: [String] = []) throws -> String {
            try withKeys(keys, replies: lines) { input in
                try CinderEntry.manageIEM([], input: input, store: store) { [] }
            }
        }
        XCTAssertTrue(try menu(" \r", ["B90", "", ""]).contains("Add profile"))
        try menu("\u{1B}[B \r", ["Other", "90", "-45"])
        XCTAssertEqual(try history.load().earphones?.selected?.name, "Other")
        let actions = try menu("k \rj \r", ["B90 Blue", "", ""])
        XCTAssertTrue(actions.contains("Edit profile"))
        XCTAssertEqual(try history.load().earphones?.selected?.name, "Other")
        try menu("k \rjj \r \r")
        XCTAssertEqual(try history.load().earphones?.profiles.first?.gainPresetID, preset.id)
        try menu("k \r \r")
        XCTAssertEqual(try history.load().earphones?.selected?.name, "B90 Blue")
        let before = try history.load()
        XCTAssertThrowsError(try menu(" \rk \r", [""]))
        XCTAssertThrowsError(try menu(" \rq"))
        XCTAssertEqual(try history.load(), before)
        try menu(" \rk \r", ["yes"])
        XCTAssertEqual(try history.load().earphones?.profiles.map(\.name), ["Other"])
        XCTAssertNil(try history.load().earphones?.selectedID)
    }

    @MainActor func testNarrowMenusKeepSelectionConfirmationAndCancelKeysVisible() throws {
        for width: UInt16 in [32, 47, 49, 50, 64, 65, 66] {
            let text = try withKeys(" \r", columns: width) { input in
                XCTAssertEqual(try input.choice("Output", labels: ["DAC"]), 0)
            }
            let hint = try XCTUnwrap(text.split(separator: "\n").first { $0.contains("Space Select") })
            XCTAssertTrue(hint.contains("Enter"), "\(width): \(hint)")
            XCTAssertTrue(hint.contains(" q"), "\(width): \(hint)")
            XCTAssertFalse(hint.contains("…"), "\(width): \(hint)")
        }
    }

    @MainActor func testOutOfRangeNumberNeverConfirmsATruncatedPrefix() throws {
        let labels = (1...14).map { "Item \($0)" }
        for invalid in ["0120", "0015", String(repeating: "9", count: 40)] {
            let text = try withKeys(invalid + "\r3\r") { input in
                XCTAssertEqual(try input.choice("Outputs", labels: labels), 2)
            }
            XCTAssertTrue(text.contains("Enter a number from 1 to 14"))
        }
        _ = try withKeys("00012\r") { input in
            XCTAssertEqual(try input.choice("Outputs", labels: labels), 11)
        }
    }

    @MainActor func testClippedMusicRowsShowDistinctFoldersBeforeConfirmation() throws {
        let file = "Very long recording - Song 01.flac"
        let tracks = ["Album A", "Album B"].map { "/Music/\($0)/Disc 1/\(file)" }
        let labels = TerminalQuick.Music.labels(for: tracks)
        for width: UInt16 in [32, 48, 80] {
            let text = try withKeys("j \r", columns: width) { input in
                XCTAssertEqual(try input.choice("Music", labels: labels), 1)
            }
            let rows = text.split(separator: "\n")
            XCTAssertTrue(rows.contains { $0.contains("○ 1") && $0.contains("Album A") })
            XCTAssertTrue(rows.contains { $0.contains("● 2") && $0.contains("Album B") })
            if width == 80 { XCTAssertTrue(text.contains(labels[1])) }
        }
    }

    @MainActor func testLongMenusNumberEntryAndNarrowFallback() throws {
        let items = (1...14).map { "장치 \($0)\n\u{1B}[2J" }
        let text = try withKeys("k \r") { input in
            XCTAssertEqual(try input.choice("Outputs", labels: items), 13)
        }
        XCTAssertTrue(text.contains("14/14"))
        XCTAssertFalse(text.contains("\u{1B}[2J"))
        _ = try withKeys("12\r") { input in
            XCTAssertEqual(try input.choice("Outputs", labels: items), 11)
        }
        let plain = try withKeys("", columns: 20) { input in
            XCTAssertEqual(try input.output([first, second], savedUID: nil), second)
        }
        XCTAssertFalse(plain.contains("\u{1B}"))

        let shared = String(repeating: "Track", count: 10)
        let labels = ["A", "B", "B"].enumerated().map { "\(shared) \($1) \(shared) \($0)" }
        let numbered = try withKeys("", columns: 32) { input in
            XCTAssertEqual(try input.choice("Music", labels: labels), 1)
        }
        XCTAssertFalse(numbered.contains("\u{1B}"))
        XCTAssertTrue(labels.allSatisfy(numbered.contains))
    }
}
