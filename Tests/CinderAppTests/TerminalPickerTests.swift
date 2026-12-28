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
    @MainActor private func withKeys(_ keys: String, columns: UInt16 = 72,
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
        let input = TerminalInput(read: { "2" }, write: { output in
            if text.isEmpty {
                let data = Array(keys.utf8)
                XCTAssertEqual(data.withUnsafeBytes { Darwin.write(master, $0.baseAddress, $0.count) }, data.count)
            }
            text += output
        }, picker: TerminalPicker(descriptor: slave))
        try run(input)
        return text
    }

    @MainActor func testDownSpaceSavesTheRightUIDAndStartsAtSavedRowNextTime() throws {
        let text = try withKeys("\u{1B}[B ") { input in
            try CinderEntry.setDAC([], input: input, store: store) { [first, second] }
        }
        XCTAssertTrue(text.contains("Space Pick"))
        XCTAssertTrue(text.contains("#1  USB DAC"))
        XCTAssertTrue(text.contains(">  2  #2  USB DAC"))
        XCTAssertEqual(try store.loadUI()?.outputUID, second.uid)
        let next = try withKeys("\u{1B}[A ") { input in
            try CinderEntry.setDAC([], input: input, store: store) { [first, second] }
        }
        XCTAssertTrue(next.contains(">* 2"))
        XCTAssertEqual(try store.loadUI()?.outputUID, first.uid)
    }

    @MainActor func testCancellationAndDisconnectDoNotChangeSavedDevice() throws {
        try store.saveUI(UIPreferences(outputUID: first.uid))
        for key in ["q", "\u{3}", "\u{4}", "\u{1B}"] {
            XCTAssertThrowsError(try withKeys("j" + key) { input in
                try CinderEntry.setDAC([], input: input, store: store) { [first, second] }
            }) { XCTAssertTrue($0 is CancellationError) }
        }
        var lists = [[first, second], [first]].makeIterator()
        XCTAssertThrowsError(try withKeys("j ") { input in
            try CinderEntry.setDAC([], input: input, store: store) { lists.next()! }
        })
        XCTAssertEqual(try store.loadUI()?.outputUID, first.uid)
    }

    @MainActor func testLongMenusNumberEntryAndNarrowFallback() throws {
        let items = (1...14).map { "장치 \($0)\n\u{1B}[2J" }
        let text = try withKeys("k ") { input in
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
    }
}
