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

    @discardableResult private func prepare(count: Int = 3) throws -> EarphoneProfile {
        let target = EarphoneProfile(name: "Studio", targetMinutes: 60, settings: SessionSettings())
        var history = SessionHistory()
        history.earphones = EarphoneLibrary()
        try history.earphones?.save(target)
        try history.earphones?.save(EarphoneProfile(name: "Other", targetMinutes: 60, settings: SessionSettings()))
        for index in 0..<count { history.upsert(sample(index, seconds: Double(index + 1))) }
        try file.save(history)
        return target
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

    @MainActor func testStandaloneLinkIsAtomicAndKeepsTheSavedProfile() throws {
        let profile = try prepare()
        let before = try file.load()
        XCTAssertThrowsError(try command(["link", "Studio"], replies: ["all", ""]))
        XCTAssertThrowsError(try command(["link", "Unknown"], replies: ["all", "y"]))
        XCTAssertEqual(try file.load(), before)
        let text = try command(["link", "Studio"], replies: ["1,3,1", "y"])
        XCTAssertTrue(text.contains("Signal time +00:00:04"))
        let history = try file.load()
        XCTAssertEqual(history.records.map(\.earphoneID), [profile.id, nil, profile.id])
        XCTAssertEqual(history.earphones?.profiles.first?.signalSeconds, 4)
        XCTAssertEqual(history.earphones?.selected, before.earphones?.selected)
        XCTAssertTrue(try command(["link", "Studio"], replies: ["all", "y"]).contains("New total  00:00:06"))
        XCTAssertTrue(try command(["link", "Studio"]).contains("No unlinked"))
        XCTAssertEqual(try file.load().earphones?.profiles.first?.signalSeconds, 6)
    }

    @MainActor func testGUIChangeDuringCLIReviewRejectsEntireBatchAndStaleGUISelection() throws {
        let target = try prepare()
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        try model.listenForTerminalCommands()
        let original = model.sessionHistory.records
        var answers = ["all", "y"].makeIterator()
        let input = TerminalInput(read: {
            let answer = answers.next()
            if answer == "y" {
                do { try model.linkSessions([original[1]], to: target) }
                catch { XCTFail("GUI link failed: \(error)") }
            }
            return answer
        }, write: { _ in })
        XCTAssertThrowsError(try CinderEntry.manageHistory(["link", "Studio"], input: input, store: store)) {
            XCTAssertTrue($0.localizedDescription.contains("changed"))
        }
        XCTAssertEqual(model.sessionHistory.records.map(\.earphoneID), [nil, target.id, nil])
        XCTAssertEqual(model.earphones.profiles.first?.signalSeconds, 2)
        let other = try XCTUnwrap(model.activeEarphone)
        try command(["link", "Studio"], replies: ["all", "y"])
        XCTAssertThrowsError(try model.linkSessions([original[0]], to: other))
        XCTAssertEqual(model.earphones.profiles.first?.signalSeconds, 6)
        XCTAssertEqual(model.activeEarphone, other)
        XCTAssertEqual(try file.load(), model.sessionHistory)
    }

    @MainActor func testFullHistoryFitsOneOwnerRequestAndRejectsReplayOrInvalidIndices() throws {
        let profile = try prepare(count: SessionHistory.limit)
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        try model.listenForTerminalCommands()
        let snapshot = try TerminalHistory.Snapshot(model.sessionHistory)
        func request(_ indices: [Int]) -> TerminalHistory {
            .link(.init(revision: snapshot.revision, profile: profile.id, indices: indices))
        }
        for bad in [[], [-1], [0, 0], [SessionHistory.limit], [2, 1]] {
            XCTAssertThrowsError(try model.controlBurnIn(.history(request(bad))))
        }
        let batch = request(Array(snapshot.rows.indices))
        XCTAssertLessThanOrEqual(try JSONEncoder().encode(batch.request).count, 4096)
        model.armed = Date()
        XCTAssertThrowsError(try model.controlBurnIn(.history(batch)))
        model.armed = nil
        XCTAssertEqual(model.earphones.profiles.first?.signalSeconds, 0)
        try command(["link", "Studio"], replies: ["all", "y"])
        XCTAssertThrowsError(try model.controlBurnIn(.history(batch)))
        XCTAssertEqual(model.earphones.profiles.first?.signalSeconds, 125250)
        XCTAssertEqual(try file.load(), model.sessionHistory)
        try command(["unlink", "Studio"], replies: ["all", "y"])
        XCTAssertEqual(model.earphones.profiles.first?.signalSeconds, 0)
        XCTAssertTrue(model.sessionHistory.records.allSatisfy(\.canLinkEarphones))
        XCTAssertEqual(try file.load(), model.sessionHistory)
    }

    @MainActor func testUnlinkAndRelinkAcrossGUIAndCLIKeepsOneCreditAfterReload() throws {
        let target = try prepare()
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        try model.listenForTerminalCommands()
        let original = model.sessionHistory.records
        try model.linkSessions(original, to: target)
        let linked = model.sessionHistory
        let other = try XCTUnwrap(model.activeEarphone)
        XCTAssertThrowsError(try command(["unlink", "Studio"], replies: ["1", "n"]))
        XCTAssertEqual(model.sessionHistory, linked)
        try command(["unlink", "Studio"], replies: ["1,3", "y"])
        XCTAssertEqual(model.earphones.profiles.first?.signalSeconds, 2)
        XCTAssertThrowsError(try model.unlinkSessions(linked.records, from: target.id))
        try model.linkSessions([original[0]], to: other)
        try command(["link", "Other"], replies: ["all", "y"])
        XCTAssertEqual(model.activeEarphone?.signalSeconds, 4)
        XCTAssertEqual(model.earphones.profiles.first?.signalSeconds, 2)
        try model.unlinkSessions([linked.records[1]], from: target.id)
        XCTAssertThrowsError(try command(["unlink", "Studio"], replies: ["all", "y"]))
        try command(["unlink", "Other"], replies: ["all", "y"])
        XCTAssertEqual(model.activeEarphone, other)
        XCTAssertEqual(model.earphones.profiles.first, target)
        XCTAssertEqual(model.sessionHistory.records, original)
        XCTAssertEqual(try file.load(), model.sessionHistory)
    }

    @MainActor func testUnlinkCannotAffectADeletedProfileReplacement() throws {
        let old = try prepare()
        try command(["link", "Studio"], replies: ["1", "y"])
        var history = try file.load()
        history.earphones?.remove(old.id)
        let replacement = EarphoneProfile(name: old.name, targetMinutes: 60, settings: SessionSettings())
        try history.earphones?.save(replacement)
        try file.save(history)
        try command(["link", "Studio"], replies: ["all", "y"])
        XCTAssertThrowsError(try command(["unlink", "Studio"], replies: ["all", "y"]))
        let text = try command(["unlink"], replies: ["1", "all", "y"])
        XCTAssertTrue(text.contains("No totals will change"))
        let saved = try file.load()
        XCTAssertEqual(saved.earphones?.selected?.signalSeconds, 5)
        XCTAssertEqual(saved.records.map(\.earphoneID), [nil, replacement.id, replacement.id])
    }

    @MainActor func testGUIUnlinkOrPlaybackDuringReviewInvalidatesCLIWrite() throws {
        let target = try prepare()
        try command(["link", "Studio"], replies: ["all", "y"])
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        try model.listenForTerminalCommands()
        let linked = model.sessionHistory
        let snapshot = try TerminalHistory.Snapshot(linked)
        let stale = TerminalHistory.unlink(.init(revision: snapshot.revision, profile: target.id, indices: [0, 1]))
        model.armed = Date()
        XCTAssertThrowsError(try model.controlBurnIn(.history(stale)))
        XCTAssertEqual(model.sessionHistory, linked)
        model.armed = nil
        try model.unlinkSessions([linked.records[1]], from: target.id)
        XCTAssertThrowsError(try model.controlBurnIn(.history(stale)))
        XCTAssertEqual(model.earphones.profiles.first?.signalSeconds, 4)
        XCTAssertEqual(try file.load(), model.sessionHistory)
    }
}
