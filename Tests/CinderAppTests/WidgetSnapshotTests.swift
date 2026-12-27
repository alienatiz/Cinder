import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp

final class WidgetSnapshotTests: XCTestCase {
    @MainActor func testSessionAndPlanClocksStaySeparateAcrossRestPauseAndStop() throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(model.widgetSnapshot(at: now).phase, .idle)
        model.armed = now.addingTimeInterval(3600)
        let scheduled = model.widgetSnapshot(at: now)
        XCTAssertEqual(scheduled.phase, .scheduled)
        XCTAssertEqual(scheduled.deadline, model.armed)
        model.armed = nil
        let plan = PlaybackPlan(mode: .split40, sessionMinutes: 180, restMinutes: 30)
        model.settings.playbackPlan = plan
        model.planRun = try PlaybackPlanRun(plan: plan, customMinutes: 510, program: .fullCycle)
        model.state = .playing
        model.snapshot.elapsed = 600
        let playing = model.widgetSnapshot(at: now)
        XCTAssertEqual(playing.phase, .playing)
        XCTAssertEqual(playing.deadline, now.addingTimeInterval(10200))
        XCTAssertEqual(playing.finish, now.addingTimeInterval(46.5 * 3600 - 600))
        XCTAssertEqual(playing.visible(at: now.addingTimeInterval(2700)).phase, .stale)
        model.state = .paused
        let paused = model.widgetSnapshot(at: now)
        XCTAssertEqual(paused.elapsed, 600)
        XCTAssertNil(paused.deadline)
        XCTAssertNil(paused.finish)
        model.planRun?.finishSession(at: now)
        model.state = .completed
        let rest = model.widgetSnapshot(at: now)
        XCTAssertEqual(rest.phase, .resting)
        XCTAssertEqual(rest.deadline, now.addingTimeInterval(1800))
        XCTAssertEqual(rest.visible(at: now.addingTimeInterval(1800)).phase, .stale)
        model.planRun?.cancel()
        XCTAssertEqual(model.widgetSnapshot(at: now).phase, .idle)
    }

    @MainActor func testCheckpointThrottlingAndShutdownReplacePendingWrites() async throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        let url = store.directory.appendingPathComponent("status.json")
        try Data("bad data".utf8).write(to: url)
        XCTAssertNil(WidgetSnapshot.load(from: url))
        XCTAssertNil(WidgetSnapshot.load(from: nil))
        var refreshes = 0
        let publisher = try XCTUnwrap(WidgetPublisher(url: url) { refreshes += 1 })
        let now = Date()
        model.selectedMusic = ["/private/audio/track"]
        model.state = .playing
        publisher.checkpoint(model, now: now)
        publisher.checkpoint(model, now: now.addingTimeInterval(299))
        XCTAssertEqual(WidgetSnapshot.load(from: url)?.date, now)
        publisher.checkpoint(model, now: now.addingTimeInterval(300))
        XCTAssertEqual(WidgetSnapshot.load(from: url)?.date, now.addingTimeInterval(300))
        XCTAssertEqual(refreshes, 1)
        XCTAssertFalse(try String(contentsOf: url, encoding: .utf8).contains("/private"))
        publisher.changed(model)
        publisher.shutdown(model)
        await Task.yield()
        XCTAssertEqual(WidgetSnapshot.load(from: url)?.phase, .idle)
        XCTAssertEqual(refreshes, 2)
    }
}
