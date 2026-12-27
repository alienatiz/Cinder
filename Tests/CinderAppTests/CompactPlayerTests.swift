import XCTest
import AppKit
import SwiftUI
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class CompactPlayerTests: XCTestCase {
    @MainActor private func fixture() -> AppModel {
        let storage = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: storage)
        model.language = "ko"
        model.settings.hours = 1
        model.settings.playbackPlan = nil
        model.devices = [OutputDevice(id: 0, uid: "test", name: "USB DAC", transport: 0)]
        return model
    }

    @MainActor func testSharedTransportAndTimeAcrossViews() {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        let now = Date()
        let idle = CompactClock(model: model, now: now)
        XCTAssertEqual(idle.seconds, 3600)
        XCTAssertFalse(model.canStart)
        model.selectedUID = "test"
        XCTAssertTrue(model.canStart)
        model.state = .playing
        var sample = AudioSnapshot()
        sample.elapsed = 1200
        model.snapshot = sample
        model.mainWindowVisible(false)
        let playing = CompactClock(model: model, now: now)
        XCTAssertEqual(playing.label, model.stageName(2))
        XCTAssertEqual(playing.seconds, 2400)
        XCTAssertEqual(playing.progress, 1.0 / 3, accuracy: 1e-6)
        XCTAssertTrue(model.canStop)
        model.state = .paused
        XCTAssertEqual(CompactClock(model: model, now: now.addingTimeInterval(300)).seconds, 2400)
        XCTAssertEqual(model.primaryPlaybackTitle, "Resume")
        model.mainWindowVisible(true)
        XCTAssertEqual(model.state, .paused)
        XCTAssertEqual(model.snapshot, sample)
        model.stop()
        XCTAssertEqual(model.state, .idle)
        XCTAssertEqual(CompactClock(model: model, now: now).seconds, 3600)
    }

    @MainActor func testBurnInCountdownMatchesMenuBarWithMainWindowClosed() {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        model.mainWindowVisible(false)
        model.menuBarDisplay = .remaining
        model.settings.hours = 1.0 / 60
        let now = Date()
        for (elapsed, expected) in [(4.41682, 56.0), (5.0, 55.0), (59.999, 1.0), (60.0, 0.0)] {
            var sample = AudioSnapshot()
            sample.elapsed = elapsed
            model.snapshot = sample
            for state in [PlaybackState.playing, .pausing, .paused] {
                model.state = state
                let compact = CompactClock(model: model, now: now)
                let menu = MenuBarReading(model: model, elapsed: Int(elapsed), now: now)
                XCTAssertEqual(compact.seconds, expected)
                XCTAssertEqual(Cycle.time(compact.seconds), menu?.value)
            }
        }
    }

    @MainActor func testWaitsUseTheScheduleAndFinishedRunsShowSignalTime() throws {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        let now = Date()
        model.armed = now.addingTimeInterval(50.2)
        XCTAssertEqual(CompactClock(model: model, now: now).seconds, 51)
        XCTAssertEqual(CompactClock(model: model, now: now).label, model.t("Starts in"))
        XCTAssertEqual(CompactClock(model: model, now: now.addingTimeInterval(60)).seconds, 0)
        model.planRun = try PlaybackPlanRun(plan: PlaybackPlan(mode: .split40, sessionMinutes: 120, restMinutes: 15),
                                           customMinutes: 60, program: .fullCycle)
        model.planRun?.finishSession(at: now)
        model.armed = model.planRun?.nextStart
        model.state = .completed
        let rest = CompactClock(model: model, now: now.addingTimeInterval(1))
        XCTAssertEqual(rest.seconds, 899)
        XCTAssertEqual(rest.label, model.t("Next session"))
        XCTAssertTrue(model.canStop)
        XCTAssertFalse(model.canPerformPrimaryPlaybackAction)
        model.stop()
        XCTAssertNil(model.armed)
        var record = SessionRecord(startedAt: now, outputName: "DAC", settings: model.settings)
        record.signalSeconds = 3000
        record.elapsedSeconds = 3600
        record.outcome = .completed
        model.finishedSession = record
        let result = CompactClock(model: model, now: now)
        XCTAssertEqual(result.seconds, 3000)
        XCTAssertEqual(result.progress, 1)
        model.selectedUID = "test"
        model.checkOutput()
        XCTAssertEqual(CompactClock(model: model, now: now).seconds, 5)
        model.stop()
        XCTAssertEqual(CompactClock(model: model, now: now).seconds, 3000)
    }

    @MainActor func testCompactMusicControlsFollowQueueWithMainWindowClosed() async throws {
        _ = NSApplication.shared
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        model.mainWindowVisible(false)
        model.selectedUID = "test"
        model.settings.musicSource = .preset
        model.chooseMusicControls(true)
        let player = model.musicTransport
        for _ in 0..<100 where player.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNotNil(player.source)
        player.seek(8)
        XCTAssertTrue(model.showsMusicControls)
        XCTAssertEqual(player.position, 8)
        XCTAssertTrue(player.canStop)
        for language in ["en", "ko", "ja"] {
            model.language = language
            for theme in [nil, model.themes.last] {
                model.chooseTheme(theme?.id ?? "system")
                let host = NSHostingView(rootView: CompactPlayerView(model: model))
                XCTAssertEqual(host.fittingSize.width, 356, accuracy: 1)
                XCTAssertLessThan(host.fittingSize.height, 240)
            }
        }
        player.stopPlayback()
        XCTAssertEqual(player.position, 0)
        XCTAssertFalse(player.canStop)
        XCTAssertTrue(model.showsMusicControls)
        model.chooseMusicControls(false)
        XCTAssertFalse(model.showsMusicControls)
        XCTAssertEqual(model.state, .idle)
        XCTAssertNil(model.sessionRecorder)
    }

    @MainActor func testCompactControlsFitAllLanguagesAndThemes() {
        let app = NSApplication.shared
        let originalAppearance = app.appearance
        defer { app.appearance = originalAppearance }
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        model.selectedUID = "test"
        model.armed = Date().addingTimeInterval(3600)
        for language in ["en", "ko", "ja"] {
            model.language = language
            for theme in [nil, model.themes.last] {
                model.chooseTheme(theme?.id ?? "system")
                let host = NSHostingView(rootView: CompactPlayerView(model: model))
                XCTAssertEqual(host.fittingSize.width, 356, accuracy: 1)
                XCTAssertLessThan(host.fittingSize.height, 220)
                XCTAssertFalse(model.t("Compact Player").isEmpty)
            }
        }
        XCTAssertNotNil(model.armed)
        XCTAssertEqual(model.state, .idle)
    }
}
