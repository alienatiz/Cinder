import SwiftUI
import XCTest
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class GoalPlanTests: XCTestCase {
    @MainActor func testGoalUsesRemainingTimeAndDoesNotShrinkOnCheckpointOrResume() throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        let device = OutputDevice(id: 0, uid: "fake", name: "Test DAC", transport: 0)
        model.devices = [device]
        model.selectedUID = device.uid
        model.settings.playbackPlan = PlaybackPlan(mode: .split40)
        model.selectGoal()
        XCTAssertFalse(model.goalSelected)
        try model.saveEarphone(id: nil, name: "A", targetMinutes: 16, captureSetup: true)
        model.selectGoal()
        XCTAssertEqual(model.sessionDurationSeconds, 1260)
        XCTAssertEqual(model.plannedTiming?.signalSeconds, 960)
        XCTAssertEqual(model.plannedTiming?.cycleRestSeconds, 300)
        XCTAssertTrue(model.canStart)
        model.beginSessionRecord()
        var snapshot = AudioSnapshot()
        snapshot.elapsed = 1259.75
        snapshot.sound = 959.75
        model.updateSessionRecord(snapshot: snapshot, force: true)
        XCTAssertEqual(model.sessionDurationSeconds, 1260)
        model.finishSessionRecord(.stopped, snapshot: snapshot)
        let record = try XCTUnwrap(model.finishedSession)
        XCTAssertEqual(record.goalDuration, 1260)
        XCTAssertEqual(model.sessionDurationSeconds, 0.25)
        XCTAssertEqual(SessionResume(record, now: .now)?.remainingSeconds, 0.25)
        model.resumeSession(record, confirmedOutput: device, gain: model.settings.gainDB)
        XCTAssertEqual(model.state, .preparing)
        XCTAssertEqual(model.remaining, 0.25)
        model.stop()
        XCTAssertEqual(model.activeEarphone?.signalSeconds, 959.75)
        model.beginSessionRecord()
        snapshot.elapsed = 0.25
        snapshot.sound = 0.25
        model.finishSessionRecord(.completed, snapshot: snapshot)
        XCTAssertEqual(model.activeEarphone?.signalSeconds, 960)
        XCTAssertFalse(model.canStart)
        model.selectPlanMode(.continuous40)
        XCTAssertTrue(model.canStart)
        XCTAssertEqual(model.sessionDurationSeconds, 144000)
    }

    @MainActor func testGoalPlanFitsQuickPlayAndRunsOnlyOnce() throws {
        _ = NSApplication.shared
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.devices = [OutputDevice(id: 0, uid: "fake", name: "Test DAC", transport: 0)]
        model.selectedUID = "fake"
        try model.saveEarphone(id: nil, name: "A", targetMinutes: 2400, captureSetup: true)
        model.selectGoal()
        for language in ["ko", "en", "ja"] {
            model.language = language
            let host = NSHostingView(rootView: PlaybackPlanView(model: model).fixedSize())
            XCTAssertLessThanOrEqual(host.fittingSize.width, 500, language)
        }
        model.repeatDays = 1
        model.sessionCount = 5
        model.scheduleDate = Date().addingTimeInterval(3600)
        model.setSchedule()
        XCTAssertEqual(model.repeatRemaining, 1)
        model.cancelSchedule()
        model.selectEarphone(nil)
        XCTAssertFalse(model.goalSelected)
    }
}
