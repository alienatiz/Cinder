import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp
@testable import CinderPlatform

final class TerminalProfileTests: XCTestCase {
    private let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    private var history: SessionHistoryStore { SessionHistoryStore(directory: store.directory) }

    override func tearDown() {
        try? FileManager.default.removeItem(at: store.directory)
        super.tearDown()
    }

    @MainActor @discardableResult
    private func manage(_ args: [String], _ replies: [String] = []) throws -> String {
        var lines = replies.makeIterator()
        var text = ""
        let input = TerminalInput(read: { lines.next() }, write: { text += $0 })
        try CinderEntry.manageIEM(args, input: input, store: store) { [] }
        return text
    }

    @MainActor func testFirstProfileWithNoAppOrDAC() throws {
        XCTAssertTrue(try manage([]).contains("iem add"))
        try manage(["add"], ["  My B90 ", "9:00", "-42"])
        let saved = try XCTUnwrap(history.load().earphones?.selected)
        XCTAssertEqual(saved.name, "My B90")
        XCTAssertEqual(saved.targetMinutes, 540)
        XCTAssertEqual(saved.maximumGainDB, -42)
        XCTAssertEqual(saved.setup, EarphoneSetup(try store.load()))
        XCTAssertNil(try store.loadUI())
        XCTAssertTrue(try manage(["list"]).contains("* My B90  00:00:00 / 09:00:00"))
        try manage(["add", "두 번째"], ["", ""])
        let next = try XCTUnwrap(history.load().earphones?.selected)
        XCTAssertEqual(next.targetMinutes, PlaybackPlan.targetMinutes)
        XCTAssertNil(next.maximumGainDB)
        XCTAssertEqual(try history.load().earphones?.profiles.count, 2)
    }

    @MainActor func testRejectedAndCancelledAddsDoNotWrite() throws {
        try manage(["add", "B90"], ["", "-50"])
        let before = try history.load()
        XCTAssertThrowsError(try manage(["add", "b90"], ["", ""]))
        XCTAssertThrowsError(try manage(["add", "Bad\nName"]))
        for replies in [["0"], ["1:60"], ["60001"], ["", "nan"], ["", "5"], ["", "q"], [""]] {
            XCTAssertThrowsError(try manage(["add", "New"], replies))
        }
        XCTAssertThrowsError(try manage(["list", "B90"]))
        XCTAssertThrowsError(try manage(["unknown"]))
        XCTAssertEqual(try history.load(), before)
    }

    @MainActor func testOwnerPersistsOnlyWhenIdle() throws {
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        let request = TerminalEarphones.add(.init(name: "B90", minutes: 540, limit: -48))
        let command = try TerminalControl(request.request)
        for state in [PlaybackState.playing, .paused, .preparing] {
            model.state = state
            XCTAssertThrowsError(try model.controlBurnIn(command))
            XCTAssertEqual(model.state, state)
            XCTAssertNil(try history.load().earphones)
        }
        model.state = .idle
        _ = try model.controlBurnIn(command)
        XCTAssertEqual(try history.load().earphones?.selected?.name, "B90")
        XCTAssertEqual(model.settings.gainDB, -48)
        XCTAssertEqual(model.state, .idle)
    }
}
