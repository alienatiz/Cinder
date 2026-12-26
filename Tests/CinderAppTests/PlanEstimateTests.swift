import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp

final class PlanEstimateTests: XCTestCase {
    @MainActor func testSplitEstimateIncludesFutureSessionsAndRest() throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        let plan = PlaybackPlan(mode: .split40, sessionMinutes: 180, restMinutes: 30)
        model.settings.playbackPlan = plan
        model.planRun = try PlaybackPlanRun(plan: plan, customMinutes: 510, program: .fullCycle)
        model.state = .playing
        var snapshot = AudioSnapshot(); snapshot.elapsed = 600; model.snapshot = snapshot
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(model.estimatedPlanEnd(at: now), now.addingTimeInterval(46.5 * 3600 - 600))
        model.planRun?.finishSession(at: now); model.state = .completed; model.snapshot = AudioSnapshot()
        XCTAssertEqual(model.estimatedPlanEnd(at: now), now.addingTimeInterval(43.5 * 3600))
        // The last session is only an hour. A late start must shift the estimate.
        for _ in 1..<13 {
            let due = try XCTUnwrap(model.planRun?.nextStart)
            XCTAssertEqual(model.planRun?.startNextSession(at: due), true)
            model.planRun?.finishSession(at: due.addingTimeInterval(180 * 60))
        }
        let last = try XCTUnwrap(model.planRun?.nextStart)
        let late = last.addingTimeInterval(5)
        XCTAssertEqual(model.estimatedPlanEnd(at: late), late.addingTimeInterval(3600))
        XCTAssertEqual(model.planRun?.startNextSession(at: late), true)
        model.state = .playing
        model.snapshot = snapshot
        XCTAssertEqual(model.estimatedPlanEnd(at: late), late.addingTimeInterval(3000))
    }
    @MainActor func testNoFinishEstimateWhileIdlePreparingOrPaused() {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        for state in [PlaybackState.idle, .preparing, .paused, .failed, .completed] {
            model.state = state
            XCTAssertNil(model.estimatedPlanEnd(at: Date()))
        }
    }
}
