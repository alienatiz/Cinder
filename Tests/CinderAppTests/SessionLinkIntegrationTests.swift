import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp

final class SessionLinkIntegrationTests: XCTestCase {
    @MainActor func testCLIEditInvalidatesBothOpenLinkAndUnlinkPreviews() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = SettingsStore(directory: root)
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: root) }
        model.beginSessionRecord()
        var snapshot = AudioSnapshot()
        snapshot.elapsed = 17.94
        snapshot.sound = snapshot.elapsed
        model.finishSessionRecord(.stopped, snapshot: snapshot)
        try model.saveEarphone(id: nil, name: "Studio", targetMinutes: 60, captureSetup: true)
        let profile = try XCTUnwrap(model.activeEarphone)
        try model.listenForTerminalCommands()

        func edit(_ action: String) throws {
            var replies = ["all", "y"].makeIterator()
            let input = TerminalInput(read: { replies.next() }, write: { _ in })
            try CinderEntry.manageHistory([action, profile.name], input: input, store: store)
        }

        let records = model.sessionHistory.records
        let link = SessionLinksView(model: model, records: records, selected: records.first)
        XCTAssertTrue(link.isCurrent)
        try edit("link")
        XCTAssertFalse(link.isCurrent)
        XCTAssertEqual(model.activeEarphone?.signalSeconds, snapshot.sound)

        let linked = model.sessionHistory.records
        let unlink = SessionLinksView(model: model, records: linked, selected: linked.first, unlinkFrom: profile.id)
        XCTAssertTrue(unlink.isCurrent)
        try edit("unlink")
        XCTAssertFalse(unlink.isCurrent)
        XCTAssertEqual(model.activeEarphone?.signalSeconds, 0)
        XCTAssertEqual(model.sessionHistory.records, records)
    }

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
        let linked = try XCTUnwrap(model.finishedSession)
        try model.unlinkSessions([linked], from: target.id)
        XCTAssertEqual(model.finishedSession, original)
        XCTAssertEqual(model.sessionHistory, before)
        XCTAssertEqual(try SessionHistoryStore(directory: root).load(), before)
        XCTAssertThrowsError(try model.unlinkSessions([linked], from: target.id))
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

    @MainActor func testUnlinkUpdatesRemainingGoalOnlyAfterSuccessfulSave() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: root))
        defer { model.shutdown(); try? FileManager.default.removeItem(at: root) }
        model.beginSessionRecord()
        var snapshot = AudioSnapshot()
        snapshot.elapsed = 1200
        snapshot.sound = 900
        model.finishSessionRecord(.stopped, snapshot: snapshot)
        try model.saveEarphone(id: nil, name: "Studio", targetMinutes: 60, captureSetup: true)
        let profile = try XCTUnwrap(model.activeEarphone)
        model.selectGoal()
        XCTAssertEqual(model.goalTiming?.signalSeconds, 3600)
        try model.linkSessions(model.sessionHistory.records, to: profile)
        XCTAssertEqual(model.goalTiming?.signalSeconds, 2700)
        let linked = model.sessionHistory
        let file = SessionHistoryStore(directory: root).file
        let saved = root.appendingPathComponent("previous.json")
        try FileManager.default.moveItem(at: file, to: saved)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        XCTAssertThrowsError(try model.unlinkSessions(linked.records, from: profile.id))
        XCTAssertEqual(model.sessionHistory, linked)
        XCTAssertEqual(model.goalTiming?.signalSeconds, 2700)
        try FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: saved, to: file)
        try model.unlinkSessions(linked.records, from: profile.id)
        XCTAssertEqual(model.goalTiming?.signalSeconds, 3600)
        XCTAssertEqual(model.activeEarphone, profile)
    }
}
