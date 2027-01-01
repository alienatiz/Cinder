import XCTest
import CinderCore
import CinderStorage

final class SessionLinkTests: XCTestCase {
    private let first = EarphoneProfile(name: "First", targetMinutes: 60, settings: SessionSettings())
    private let second = EarphoneProfile(name: "Second", targetMinutes: 90, settings: SessionSettings())

    private func history() throws -> SessionHistory {
        var result = SessionHistory()
        var library = EarphoneLibrary()
        try library.save(first)
        try library.save(second)
        result.earphones = library
        return result
    }

    private func session(_ seconds: Double, outcome: SessionOutcome = .completed) -> SessionRecord {
        var run = SessionRecord(startedAt: Date(), outputName: "DAC", settings: SessionSettings())
        run.elapsedSeconds = seconds + 300
        run.pausedSeconds = 120
        run.betweenRestSeconds = 900
        run.preparingSeconds = 10
        run.signalSeconds = seconds
        run.outcome = outcome
        if outcome != .active { run.endedAt = run.startedAt.addingTimeInterval(run.elapsedSeconds) }
        return run
    }

    func testBatchCountsOnlySignalAndSurvivesReloadWithoutSelectingTheProfile() throws {
        var history = try history()
        var completed = session(27000)
        completed.elapsedSeconds = 32400
        let partial = session(17.75, outcome: .stopped)
        history.upsert(completed)
        history.upsert(partial)
        let order = history.records.map(\.id)
        try history.linkSessions([completed.id, partial.id, completed.id], to: first.id)
        XCTAssertEqual(history.records.map(\.id), order)
        XCTAssertTrue(history.records.allSatisfy { $0.earphoneID == first.id && $0.earphoneName == first.name })
        XCTAssertEqual(history.earphones?.profiles.first?.signalSeconds, 27017.75)
        XCTAssertEqual(history.earphones?.selected, second)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SessionHistoryStore(directory: root)
        try store.save(history)
        var reloaded = try store.load()
        XCTAssertEqual(reloaded, history)
        XCTAssertThrowsError(try reloaded.linkSessions([completed.id], to: first.id))
        XCTAssertThrowsError(try reloaded.linkSessions([completed.id], to: second.id))
        reloaded.upsert(completed)
        XCTAssertEqual(reloaded, history)
    }

    func testRejectsEntireBatchOnInvalidSelection() throws {
        var history = try history()
        let valid = session(45)
        let assigned = session(80)
        history.upsert(valid)
        history.upsert(assigned)
        try history.linkSessions([assigned.id], to: second.id)
        let invalid = [session(0), session(5, outcome: .active), session(3, outcome: .missedSchedule)]
        for record in invalid { history.upsert(record) }
        let before = history
        for id in invalid.map(\.id) + [assigned.id, UUID()] {
            XCTAssertThrowsError(try history.linkSessions([valid.id, id], to: first.id))
            XCTAssertEqual(history, before)
        }
        XCTAssertThrowsError(try history.linkSessions([], to: first.id))
        XCTAssertThrowsError(try history.linkSessions([valid.id], to: UUID()))
        XCTAssertEqual(history, before)
    }

    func testResumingALinkedRecordOnlyCreditsNewSignal() throws {
        var history = try history()
        let stopped = session(900, outcome: .interrupted)
        history.upsert(stopped)
        try history.linkSessions([stopped.id], to: second.id)
        let resume = try XCTUnwrap(SessionResume(history.records[0], now: Date()))
        var recorder = SessionRecorder(resuming: resume, outputName: "DAC", now: Date(), uptime: 0)
        var sample = resume.snapshot
        sample.elapsed = 1275
        sample.sound = 975
        recorder.update(snapshot: sample, phase: .playing, gain: -40, now: Date(), uptime: 75)
        history.upsert(recorder.record)
        history.upsert(recorder.record)
        XCTAssertEqual(history.earphones?.selected?.signalSeconds, 975)
        XCTAssertEqual(history.records.count, 1)
    }
}
