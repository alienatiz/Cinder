import XCTest
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class ResumeSessionTests: XCTestCase {
    @MainActor func testResumeConfirmsOutputGainProfileAndDoesNotRestoreSchedule() throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let original = AppModel(storage: store)
        original.settings.program = .pink
        try original.saveEarphone(id: nil, name: "A", targetMinutes: 60, captureSetup: true)
        original.beginSessionRecord()
        var s = AudioSnapshot()
        s.elapsed = 303.25; s.sound = 303.25
        original.finishSessionRecord(.appQuit, snapshot: s)
        original.shutdown()
        let model = AppModel(storage: store)
        defer { model.shutdown() }
        let record = try XCTUnwrap(model.sessionHistory.records.first)
        let device = OutputDevice(id: 0, uid: "test", name: "New output", transport: 0)
        model.devices = [device]
        model.selectedUID = ""
        model.settings.gainDB = -55
        XCTAssertNotNil(model.resumeProblem(record))
        model.selectedUID = device.uid
        model.selectEarphone(nil)
        XCTAssertNotNil(model.resumeProblem(record))
        model.selectEarphone(record.earphoneID)
        model.resumeSession(record, confirmedOutput: device, gain: -30)
        XCTAssertEqual(model.state, .idle)
        model.armed = Date().addingTimeInterval(500)
        model.resumeSession(record, confirmedOutput: device, gain: -55)
        XCTAssertEqual(model.state, .idle)
        model.armed = nil
        model.resumeSession(record, confirmedOutput: device, gain: -55)
        XCTAssertEqual(model.state, .preparing)
        XCTAssertEqual(model.settings.selectedProgram, .pink)
        XCTAssertEqual(model.settings.gainDB, -55)
        XCTAssertEqual(model.snapshot.elapsed, 303.25)
        XCTAssertNil(model.armed)
        XCTAssertNil(model.repeatAnchor)
        model.stop() // Cancel before queued audio preparation can run.
        XCTAssertEqual(model.finishedSession?.elapsedSeconds, 303.25)
        XCTAssertEqual(model.activeEarphone?.signalSeconds, 303.25)
        XCTAssertEqual(model.sessionHistory.records.count, 1)
        XCTAssertNotNil(model.resumeProblem(record))
    }
}
