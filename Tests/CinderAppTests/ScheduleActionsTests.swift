import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp
@testable import CinderPlatform

final class ScheduleActionsTests: XCTestCase {
    @MainActor func testOnlyPendingRepeatsKeepTheScheduleAfterCompletion() throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.settings.keepAwake = false
        model.state = .completed
        let anchor = Date().addingTimeInterval(-3600)
        for days in [0, 1] {
            model.repeatDays = days
            model.repeatAnchor = anchor
            model.repeatRemaining = days
            if days > 0 {
                model.rearmRepeat()
                XCTAssertGreaterThan(try XCTUnwrap(model.armed), Date())
                XCTAssertEqual(model.repeatAnchor, anchor)
                model.armed = nil
                model.repeatRemaining = 0
            }

            model.scheduleMessage = model.t("Scheduled session started.")
            model.rearmRepeat()
            XCTAssertNil(model.armed)
            XCTAssertNil(model.repeatAnchor)
            XCTAssertTrue(model.scheduleMessage.isEmpty)
            XCTAssertEqual(model.state, .completed)
        }
    }

    @MainActor func testManualSplitRestartDoesNotShowScheduledPreparation() throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        let device = OutputDevice(id: 0, uid: "test", name: "Test", transport: 0)
        model.devices = [device]
        model.selectedUID = device.uid
        model.settings.keepAwake = false
        let plan = PlaybackPlan(mode: .split40, sessionMinutes: 60, restMinutes: 30)
        model.settings.playbackPlan = plan
        model.planRun = try PlaybackPlanRun(plan: plan, customMinutes: 60, program: .fullCycle)
        model.planRun?.finishSession(at: Date().addingTimeInterval(-1801))
        model.armed = model.planRun?.nextStart
        model.scheduleMessage = model.t("Resting between sessions")

        model.checkSchedule()
        XCTAssertEqual(model.state, .preparing)
        XCTAssertTrue(model.scheduleMessage.isEmpty)
        model.stop()
    }
}
