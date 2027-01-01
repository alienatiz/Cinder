import XCTest
import CinderCore
import CinderStorage

final class EarphoneProfileTests: XCTestCase {
    private let settings = SessionSettings()

    func testExistingHistoryLoadsWithoutProfilesAndDuplicateNamesAreRejected() throws {
        var history = SessionHistory()
        history.upsert(SessionRecord(startedAt: Date(), outputName: "DAC", settings: settings))
        let data = try JSONEncoder().encode(history)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("earphone"))
        let old = try JSONDecoder().decode(SessionHistory.self, from: data)
        XCTAssertNil(old.earphones)
        XCTAssertNil(old.records.first?.earphoneID)
        var library = EarphoneLibrary()
        let original = EarphoneProfile(name: "Studio", targetMinutes: 90, settings: settings)
        try library.save(original)
        for name in ["", " ", "a\nb", "studio", String(repeating: "a", count: 65)] {
            XCTAssertThrowsError(try library.save(EarphoneProfile(name: name, targetMinutes: 60, settings: settings)))
        }
        for minutes in [0, -1, 60001] {
            XCTAssertThrowsError(try library.save(EarphoneProfile(name: "Test", targetMinutes: minutes, settings: settings)))
        }
        XCTAssertEqual(library.profiles, [original])
    }

    func testRepeatedCheckpointsAndInterruptedRecoveryDoNotDoubleCount() throws {
        var history = SessionHistory()
        let profile = EarphoneProfile(name: "A", targetMinutes: 1, settings: settings)
        var library = EarphoneLibrary()
        try library.save(profile)
        history.earphones = library
        var run = SessionRecord(startedAt: Date(), outputName: "DAC", settings: settings, earphone: profile)
        run.elapsedSeconds = 900; run.signalSeconds = 45; run.betweenRestSeconds = 20; run.pausedSeconds = 100
        history.upsert(run)
        history.upsert(run)
        XCTAssertEqual(history.earphones?.selected?.signalSeconds, 45)
        XCTAssertEqual(history.earphones?.selected?.progress, 0.75)
        run.signalSeconds = 80
        history.upsert(run)
        XCTAssertTrue(history.recoverInterrupted())
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SessionHistoryStore(directory: root)
        try store.save(history)
        let restored = try store.load()
        XCTAssertEqual(restored.earphones?.selected?.signalSeconds, 80)
        XCTAssertEqual(restored.earphones?.selected?.progress, 1)
        XCTAssertEqual(restored.records.first?.outcome, .interrupted)
    }

    func testStaleCheckpointCannotDropAnExistingLinkOrRollBackSignalTime() throws {
        var history = SessionHistory()
        let profile = EarphoneProfile(name: "Studio", targetMinutes: 60, settings: settings)
        history.earphones = EarphoneLibrary()
        try history.earphones?.save(profile)
        var run = SessionRecord(startedAt: Date(), outputName: "DAC", settings: settings, earphone: profile)
        run.elapsedSeconds = 80
        run.signalSeconds = 60
        history.upsert(run)
        var stale = SessionRecord(id: run.id, startedAt: run.startedAt, outputName: "DAC", settings: settings)
        stale.elapsedSeconds = 80
        stale.signalSeconds = 60
        history.upsert(stale)
        XCTAssertEqual(history.records, [run])
        history.upsert(run)
        XCTAssertEqual(history.earphones?.selected?.signalSeconds, 60)

        var unlinked = SessionHistory()
        unlinked.upsert(stale)
        unlinked.upsert(run)
        stale.signalSeconds = 10
        unlinked.upsert(stale)
        XCTAssertNil(unlinked.records.first?.earphoneID)
        XCTAssertEqual(unlinked.records.first?.signalSeconds, 60)
    }

    func testTotalsSurviveHistoryLimitAndClockRollback() throws {
        let profile = EarphoneProfile(name: "A", targetMinutes: 120, settings: settings)
        var history = SessionHistory()
        var library = EarphoneLibrary()
        try library.save(profile)
        history.earphones = library
        for i in 1...501 {
            var record = SessionRecord(startedAt: Date(timeIntervalSince1970: Double(i)), outputName: "DAC",
                                       settings: settings, earphone: profile)
            record.elapsedSeconds = 60; record.signalSeconds = 50
            record.outcome = .completed; record.endedAt = record.startedAt
            history.upsert(record)
        }
        var live = SessionRecord(startedAt: Date(timeIntervalSince1970: 0), outputName: "DAC",
                                 settings: settings, earphone: profile)
        live.elapsedSeconds = 10; live.signalSeconds = 10
        history.upsert(live)
        live.elapsedSeconds = 15; live.signalSeconds = 15
        history.upsert(live)
        XCTAssertEqual(history.records.count, 500)
        XCTAssertEqual(history.earphones?.selected?.signalSeconds, 501 * 50 + 15)
        try history.validate()
    }
}
