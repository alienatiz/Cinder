import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp

final class EarphoneIntegrationTests: XCTestCase {
    @MainActor func testManualSetupNeverChangesOutputGainPlaylistOrStartsPlayback() throws {
        let storage = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: storage)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: storage.directory) }
        model.settings.program = .band
        model.settings.hours = 4
        model.settings.playbackPlan = PlaybackPlan(mode: .split40, sessionMinutes: 90, restMinutes: 15)
        try model.saveEarphone(id: nil, name: "A", targetMinutes: 90, captureSetup: true)
        let a = try XCTUnwrap(model.activeEarphone)
        model.settings.program = .sweep
        model.settings.playbackPlan = nil
        model.settings.gainDB = -56
        model.selectedUID = "original"
        model.selectedMusic = ["/private/sample"]
        try model.saveEarphone(id: nil, name: "B", targetMinutes: 120, captureSetup: true)
        let b = try XCTUnwrap(model.activeEarphone)
        model.selectEarphone(a.id)
        XCTAssertEqual(model.settings.selectedProgram, .sweep)
        model.applyEarphoneSetup()
        XCTAssertEqual(model.settings.selectedProgram, .band)
        XCTAssertEqual(model.settings.selectedPlan.sessionMinutes, 90)
        XCTAssertEqual(model.settings.selectedPlan.restMinutes, 15)
        XCTAssertEqual(model.settings.gainDB, -56)
        XCTAssertEqual(model.selectedUID, "original")
        XCTAssertEqual(model.selectedMusic, ["/private/sample"])
        XCTAssertNil(model.armed)
        XCTAssertEqual(model.state, .idle)
        model.armed = Date().addingTimeInterval(500)
        model.selectEarphone(b.id)
        XCTAssertEqual(model.activeEarphone?.id, a.id)
        model.armed = nil
        model.beginSessionRecord()
        model.selectEarphone(b.id)
        model.deleteEarphone(a.id)
        XCTAssertThrowsError(try model.saveEarphone(id: a.id, name: "Changed", targetMinutes: 10, captureSetup: false))
        XCTAssertEqual(model.activeEarphone?.id, a.id)
        var snapshot = AudioSnapshot()
        snapshot.elapsed = 900; snapshot.sound = 700
        model.updateSessionRecord(snapshot: snapshot, force: true)
        model.finishSessionRecord(.stopped, snapshot: snapshot)
        XCTAssertEqual(model.activeEarphone?.signalSeconds, 700)
        XCTAssertEqual(model.earphones.profiles.last?.signalSeconds, 0)
        try model.saveEarphone(id: a.id, name: "A2", targetMinutes: 200, captureSetup: false)
        XCTAssertEqual(model.activeEarphone?.name, "A2")
        XCTAssertEqual(model.activeEarphone?.signalSeconds, 700)
        let record = try XCTUnwrap(model.finishedSession)
        XCTAssertEqual(record.earphoneName, "A")
        XCTAssertFalse(model.sessionSummary(record).contains(a.id.uuidString))
        model.historyWriter.flush()
        let history = try SessionHistoryStore(directory: storage.directory).load()
        XCTAssertEqual(history.earphones, model.earphones)
        model.deleteEarphone(a.id)
        XCTAssertNil(model.activeEarphone)
        XCTAssertEqual(model.sessionHistory.records.first?.earphoneName, "A")
    }

    @MainActor func testProfileSurvivesRelaunchAndCanBeDeselected() throws {
        let storage = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let first = AppModel(storage: storage)
        try first.saveEarphone(id: nil, name: "Portable", targetMinutes: 60, captureSetup: true)
        first.shutdown()
        let model = AppModel(storage: storage)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: storage.directory) }
        XCTAssertEqual(model.activeEarphone?.name, "Portable")
        model.selectEarphone(nil)
        model.beginSessionRecord()
        XCTAssertNil(model.sessionRecorder?.record.earphoneID)
        XCTAssertEqual(model.earphones.profiles.count, 1)
        XCTAssertNil(model.activeEarphone)
    }
}
