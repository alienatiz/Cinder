import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp

final class TerminalHistoryTests: XCTestCase {
    private let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    private var file: SessionHistoryStore { SessionHistoryStore(directory: store.directory) }

    override func tearDown() {
        try? FileManager.default.removeItem(at: store.directory)
        super.tearDown()
    }

    private func sample(_ index: Int, seconds: Double = 600) -> SessionRecord {
        let start = Date(timeIntervalSince1970: Double(1_700_000_000 - index * 3600))
        var record = SessionRecord(startedAt: start, outputName: "USB\nDAC\u{1b}[2J", settings: SessionSettings())
        record.outcome = .stopped
        record.elapsedSeconds = seconds + 150
        record.signalSeconds = seconds
        record.endedAt = start.addingTimeInterval(record.elapsedSeconds)
        return record
    }

    @MainActor @discardableResult
    private func command(_ args: [String], replies: [String] = []) throws -> String {
        var lines = replies.makeIterator()
        var text = ""
        let input = TerminalInput(read: { lines.next() }, write: { text += $0 })
        try CinderEntry.manageHistory(args, input: input, store: store)
        return text
    }

    @MainActor func testListShowsRecordedTimeAndLinksWithoutWritingHistory() throws {
        XCTAssertTrue(try command([]).contains("No burn-in"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.file.path))
        var history = SessionHistory()
        let profile = EarphoneProfile(name: "Studio", targetMinutes: 60, settings: SessionSettings())
        history.earphones = EarphoneLibrary()
        try history.earphones?.save(profile)
        let record = sample(1)
        history.upsert(record)
        history.upsert(sample(2, seconds: 0))
        try history.linkSessions([record.id], to: profile.id)
        try file.save(history)
        let bytes = try Data(contentsOf: file.file)
        let text = try command(["list"])
        XCTAssertTrue(text.contains("00:10:00"))
        XCTAssertFalse(text.contains("00:12:30"))
        XCTAssertTrue(text.contains("Studio"))
        XCTAssertTrue(text.contains("Unlinked"))
        XCTAssertEqual(text.split(separator: "\n").count, 3)
        XCTAssertFalse(text.contains("\u{1b}"))
        XCTAssertThrowsError(try command(["list", "extra"]))
        XCTAssertThrowsError(try command(["delete"]))
        XCTAssertEqual(try Data(contentsOf: file.file), bytes)
    }

    @MainActor func testListReadsLiveOwnerWithoutRecoveringAnActiveSession() throws {
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        try model.listenForTerminalCommands()
        let active = SessionRecord(startedAt: Date(), outputName: "Live DAC", settings: SessionSettings())
        model.sessionHistory.upsert(active)
        model.state = .paused
        let text = try command(["list"])
        XCTAssertTrue(text.contains("Live DAC"))
        XCTAssertTrue(text.contains("In progress"))
        XCTAssertEqual(model.sessionHistory.records, [active])
        XCTAssertEqual(model.state, .paused)
        model.historyWritable = false
        XCTAssertThrowsError(try command(["list"]))
    }
}
