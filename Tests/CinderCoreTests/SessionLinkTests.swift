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

    private func session(_ seconds: Double, outcome: SessionOutcome = .completed, startedAt: Date = Date()) -> SessionRecord {
        var run = SessionRecord(startedAt: startedAt, outputName: "DAC", settings: SessionSettings())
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

    func testMissedRestartKeepsCompletedSignalAvailableForProfileChanges() throws {
        var history = try history()
        var settings = SessionSettings()
        settings.playbackPlan = PlaybackPlan(mode: .split40, sessionMinutes: 60, restMinutes: 30)
        let start = Date()
        var recorder = SessionRecorder(settings: settings, outputName: "DAC", now: start, uptime: 0, earphone: first)
        var audio = AudioSnapshot()
        audio.elapsed = 3600
        audio.sound = 3000
        recorder.update(snapshot: audio, phase: .playing, gain: -40, now: start.addingTimeInterval(3600), uptime: 3600)
        recorder.completeSession()
        recorder.finish(.missedSchedule, at: start.addingTimeInterval(5500))
        history.upsert(recorder.record)

        let id = recorder.record.id
        try history.unlinkSessions([id], from: first.id)
        XCTAssertEqual(history.earphones?.profiles.first?.signalSeconds, 0)
        try history.linkSessions([id], to: second.id)
        XCTAssertThrowsError(try history.linkSessions([id], to: second.id))
        XCTAssertEqual(history.earphones?.selected?.signalSeconds, 3000)
        XCTAssertEqual(history.records.first?.outcome, .missedSchedule)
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

    func testUnlinkIsAtomicAndAStaleCheckpointCannotCreditAgain() throws {
        var history = try history()
        let a = session(22.5)
        let b = session(120, outcome: .stopped)
        let c = session(42)
        for record in [a, b, c] { history.upsert(record) }
        try history.linkSessions([a.id, b.id], to: first.id)
        try history.linkSessions([c.id], to: second.id)
        let linked = history
        for ids: Set<UUID> in [[], [a.id, c.id], [a.id, UUID()]] {
            XCTAssertThrowsError(try history.unlinkSessions(ids, from: first.id))
            XCTAssertEqual(history, linked)
        }
        try history.unlinkSessions([a.id], from: first.id)
        let detached = history
        XCTAssertEqual(history.earphones?.profiles.first?.signalSeconds, 120)
        XCTAssertEqual(history.records.first { $0.id == a.id }, a)
        XCTAssertThrowsError(try history.unlinkSessions([a.id], from: first.id))
        history.upsert(try XCTUnwrap(linked.records.first { $0.id == a.id }))
        XCTAssertEqual(history, detached)
        try history.linkSessions([a.id], to: second.id)
        XCTAssertEqual(history.earphones?.selected?.signalSeconds, 64.5)
        try history.unlinkSessions([a.id, c.id], from: second.id)
        XCTAssertEqual(history.earphones?.selected?.signalSeconds, 0)
        XCTAssertEqual(history.earphones?.profiles.first?.signalSeconds, 120)
    }

    func testUnlinkPreservesLifetimeCreditOutsideHistoryLimit() throws {
        var history = try history()
        let earlier = session(3600, startedAt: Date(timeIntervalSince1970: 0))
        history.upsert(earlier)
        try history.linkSessions([earlier.id], to: first.id)
        for _ in 1..<SessionHistory.limit { history.upsert(session(10)) }
        let latest = session(22)
        history.upsert(latest)
        XCTAssertFalse(history.records.contains { $0.id == earlier.id })
        try history.linkSessions([latest.id], to: first.id)
        try history.unlinkSessions([latest.id], from: first.id)
        XCTAssertEqual(history.earphones?.profiles.first?.signalSeconds, 3600)
    }

    func testUnlinkDeletedProfileDoesNotDebitReplacementWithSameName() throws {
        var history = try history()
        let a = session(75)
        let b = session(150)
        history.upsert(a)
        history.upsert(b)
        try history.linkSessions([a.id], to: first.id)
        history.earphones?.remove(first.id)
        let replacement = EarphoneProfile(name: first.name, targetMinutes: 60, settings: SessionSettings())
        try history.earphones?.save(replacement)
        try history.linkSessions([b.id], to: replacement.id)
        try history.unlinkSessions([a.id], from: first.id)
        XCTAssertEqual(history.earphones?.selected?.signalSeconds, 150)
        try history.linkSessions([a.id], to: replacement.id)
        XCTAssertEqual(history.earphones?.selected?.signalSeconds, 225)
    }

    func testGoalSessionKeepsExactDurationAcrossUnlinkAndRelink() throws {
        var history = try history()
        let start = Date()
        var recorder = SessionRecorder(settings: SessionSettings(), outputName: "DAC", now: start, uptime: 0,
                                       earphone: first, goalDuration: 1260.25)
        var sample = AudioSnapshot()
        sample.elapsed = 100
        sample.sound = 95
        recorder.update(snapshot: sample, phase: .playing, gain: -40, now: start, uptime: 100)
        history.upsert(recorder.record)
        let id = recorder.record.id
        XCTAssertThrowsError(try history.unlinkSessions([id], from: first.id))
        recorder.finish(.stopped, at: start.addingTimeInterval(100))
        history.upsert(recorder.record)
        let linked = history
        try history.unlinkSessions([id], from: first.id)
        let data = try JSONEncoder().encode(history)
        var restored = try JSONDecoder().decode(SessionHistory.self, from: data)
        try restored.validate()
        XCTAssertNil(SessionResume(restored.records[0], now: start))
        XCTAssertEqual(restored.earphones?.profiles.first?.signalSeconds, 0)
        try restored.linkSessions([id], to: first.id)
        XCTAssertEqual(restored, linked)
        XCTAssertEqual(SessionResume(restored.records[0], now: start)?.remainingSeconds, 1160.25)
    }
}
