import XCTest
import SwiftUI
import CinderCore
import CinderStorage
@testable import CinderApp

final class MenuBarLabelTests: XCTestCase {
    @MainActor private func fixture() -> AppModel {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: directory))
        model.settings.hours = 1
        model.language = "en"
        return model
    }

    @MainActor func testSessionCountdownFollowsPlaybackWithWindowClosed() {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        let now = Date()
        for state in [PlaybackState.idle, .preparing, .stopping, .failed, .completed] {
            model.state = state
            XCTAssertNil(MenuBarReading(model: model, elapsed: 600, now: now))
        }
        model.state = .playing
        model.mainWindowVisible(false)
        XCTAssertEqual(MenuBarReading(model: model, elapsed: 0, now: now)?.value, "01:00:00")
        for state in [PlaybackState.playing, .pausing, .paused] {
            model.state = state
            XCTAssertEqual(MenuBarReading(model: model, elapsed: 600, now: now.addingTimeInterval(500))?.value, "00:50:00")
        }
        XCTAssertEqual(MenuBarReading(model: model, elapsed: 3599, now: now)?.value, "00:00:01")
        XCTAssertEqual(MenuBarReading(model: model, elapsed: 3601, now: now)?.value, "00:00:00")
    }

    @MainActor func testScheduleUsesStartTimeAndSplitRestCountsDownToNextSession() throws {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        let now = Date()
        let start = now.addingTimeInterval(90000)
        model.armed = start
        XCTAssertEqual(MenuBarReading(model: model, elapsed: 0, now: now)?.value,
                       start.formatted(date: .omitted, time: .shortened))
        model.planRun = try PlaybackPlanRun(plan: PlaybackPlan(mode: .split40, sessionMinutes: 120, restMinutes: 15),
                                           customMinutes: 60, program: .fullCycle)
        model.planRun?.finishSession(at: now)
        model.armed = model.planRun?.nextStart
        model.state = .completed
        XCTAssertEqual(MenuBarReading(model: model, elapsed: 0, now: now.addingTimeInterval(1.2))?.value, "00:14:59")
        model.cancelSchedule()
        XCTAssertNil(MenuBarReading(model: model, elapsed: 0, now: now))
    }
}
