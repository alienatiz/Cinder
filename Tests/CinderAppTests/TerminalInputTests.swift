import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp
@testable import CinderPlatform

final class TerminalInputTests: XCTestCase {
    private let a = OutputDevice(id: 1, uid: "a", name: "DAC", transport: 0)
    private let b = OutputDevice(id: 2, uid: "b", name: "DAC", transport: 0)

    func testInvalidRunDoesNotAskForAnOutputOrConsumeTheNextCommand() {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let input = TerminalInput(read: { XCTFail("Unexpected device prompt"); return nil }, write: { _ in })
        for args in [[], ["--minutes", "0"], ["--minutes", "15", "--signal", "fullCycle"],
                     ["--minutes", "5", "--gain", "-5"], ["--minutes", "10", "--unknown", "x"],
                     ["--minutes", "1", "--minutes", "2"], ["--minutes", "10", "--device"]] {
            XCTAssertThrowsError(try TerminalPlan.resolve(args, store: store, prompt: input) {
                XCTFail("Unexpected device query for \(args)")
                return [a]
            }) { XCTAssertFalse($0 is CancellationError) }
        }
    }

    func testMissingOutputRequiresExplicitSelectionAndRejectsReplacements() throws {
        var lines = ["", "0", "3", "2"].makeIterator()
        var output = ""
        let input = TerminalInput(read: { lines.next() }, write: { output += $0 })
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.directory) }
        try store.saveUI(UIPreferences(outputUID: "offline"))
        let plan = try TerminalPlan.resolve(["--minutes", "540"], store: store, prompt: input) { [a, b] }
        XCTAssertFalse(output.contains("[saved]"))
        XCTAssertEqual(try plan.device(in: [b, a]), b)
        XCTAssertThrowsError(try plan.device(in: [a]))
        let reconnected = OutputDevice(id: 3, uid: "b", name: "DAC", transport: 0)
        XCTAssertThrowsError(try plan.device(in: [reconnected]))
        XCTAssertEqual(plan.hours, 9)
    }

    func testOnlyConnectedSavedOutputAcceptsReturnAndCancellationNeverChoosesAnOutput() throws {
        let input = TerminalInput(read: { "" }, write: { _ in })
        XCTAssertEqual(try input.output([a,b], savedUID: "b"), b)
        XCTAssertThrowsError(try input.output([], savedUID: nil))
        for answer in ["cancel", "q", nil] {
            let prompt = TerminalInput(read: { answer }, write: { _ in })
            XCTAssertThrowsError(try prompt.output([a,b], savedUID: nil)) { XCTAssertTrue($0 is CancellationError) }
        }
    }
}
