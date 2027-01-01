import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp

final class SessionLinkIntegrationTests: XCTestCase {
    @MainActor func testSaveUpdatesTheResultWithoutChangingPlaybackOrProfileSelection() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: root))
        defer { model.shutdown(); try? FileManager.default.removeItem(at: root) }
        model.beginSessionRecord()
        var snapshot = AudioSnapshot()
        snapshot.elapsed = 1200
        snapshot.sound = 900
        model.finishSessionRecord(.stopped, snapshot: snapshot)
        let original = try XCTUnwrap(model.finishedSession)
        try model.saveEarphone(id: nil, name: "Studio", targetMinutes: 60, captureSetup: true)
        let target = try XCTUnwrap(model.activeEarphone)
        model.selectEarphone(nil)
        let settings = model.settings
        let uid = model.selectedUID
        let before = model.sessionHistory
        model.armed = Date().addingTimeInterval(3600)
        XCTAssertThrowsError(try model.linkSessions([original], to: target))
        model.armed = nil
        XCTAssertEqual(model.sessionHistory, before)
        try model.linkSessions([original], to: target)
        XCTAssertEqual(model.sessionHistory, try SessionHistoryStore(directory: root).load())
        XCTAssertEqual(model.finishedSession?.earphoneID, target.id)
        XCTAssertEqual(model.earphones.profiles.first?.signalSeconds, 900)
        XCTAssertThrowsError(try model.linkSessions([original], to: target))
        XCTAssertNil(model.activeEarphone)
        XCTAssertEqual(model.settings, settings)
        XCTAssertEqual(model.selectedUID, uid)
        XCTAssertEqual(model.state, .idle)
    }

    @MainActor func testFailedHistoryWriteLeavesRecordAndTotalUntouched() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: root))
        defer { model.shutdown(); try? FileManager.default.removeItem(at: root) }
        model.beginSessionRecord()
        var snapshot = AudioSnapshot()
        snapshot.elapsed = 30
        snapshot.sound = 30
        model.finishSessionRecord(.stopped, snapshot: snapshot)
        try model.saveEarphone(id: nil, name: "Studio", targetMinutes: 60, captureSetup: true)
        model.historyWriter.flush()
        let file = SessionHistoryStore(directory: root).file
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        let before = model.sessionHistory
        let profile = try XCTUnwrap(model.activeEarphone)
        XCTAssertThrowsError(try model.linkSessions(before.records, to: profile))
        XCTAssertEqual(model.sessionHistory, before)
        XCTAssertNil(model.finishedSession?.earphoneID)
    }
}
