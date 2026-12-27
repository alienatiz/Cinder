import AppKit
import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp

final class MenuBarRingTests: XCTestCase {
    @MainActor func testProgressUsesCurrentSessionAndRetainsTransportState() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: directory))
        defer { model.shutdown(); try? FileManager.default.removeItem(at: directory) }
        model.planRun = try PlaybackPlanRun(plan: PlaybackPlan(mode: .split40, sessionMinutes: 120),
                                           customMinutes: 60, program: .fullCycle)
        model.state = .playing
        XCTAssertNil(MenuBarRing(model: model, elapsed: 720))
        model.menuBarDisplay = .ring
        XCTAssertNil(MenuBarReading(model: model, elapsed: 720, now: .now))
        for (elapsed, percent) in [(-1, 0), (720, 10), (3600, 50), (7199, 99), (7201, 100)] {
            let ring = try XCTUnwrap(MenuBarRing(model: model, elapsed: elapsed))
            XCTAssertEqual(ring.percent, percent)
            XCTAssertTrue(ring.image.isTemplate)
            XCTAssertTrue(ring.image === ring.image)
            XCTAssertEqual(ring.image.size, NSSize(width: 18, height: 18))
        }
        XCTAssertEqual(MenuBarRing(model: model, elapsed: 720)?.symbol, "play.fill")
        XCTAssertEqual(MenuBarRing(model: model, elapsed: 900)?.symbol, "moon.fill")
        model.state = .paused
        XCTAssertEqual(MenuBarRing(model: model, elapsed: 900)?.symbol, "pause.fill")
        for state in [PlaybackState.idle, .preparing, .stopping, .completed, .failed] {
            model.state = state
            XCTAssertNil(MenuBarRing(model: model, elapsed: 1800))
        }
        model.armed = Date()
        XCTAssertNil(MenuBarReading(model: model, elapsed: 720, now: .now))
        model.persistUI()
        XCTAssertEqual(try model.storage.loadUI()?.menuBarDisplay, .ring)
    }
}
