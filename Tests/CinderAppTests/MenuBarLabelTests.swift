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

    @MainActor func testDisplayModesAndPausedFinish() throws {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        model.state = .playing
        model.planRun = try PlaybackPlanRun(plan: PlaybackPlan(mode: .split40, sessionMinutes: 1200, restMinutes: 15),
                                           customMinutes: 60, program: .fullCycle)
        model.snapshot.elapsed = 18000
        func reading() -> String? { MenuBarReading(model: model, elapsed: 18000, now: now)?.value }
        XCTAssertEqual(reading(), "15:00:00")
        model.menuBarDisplay = .elapsed
        XCTAssertEqual(reading(), "05:00:00")
        model.menuBarDisplay = .progress
        XCTAssertEqual(reading(), "25%")
        XCTAssertEqual(MenuBarReading(model: model, elapsed: 71999, now: now)?.value, "99%")
        model.menuBarDisplay = .finish
        let end = now.addingTimeInterval(35 * 3600 + 900)
        XCTAssertEqual(reading(), end.formatted(date: .omitted, time: .shortened))
        model.state = .paused
        XCTAssertNil(reading())
        model.menuBarDisplay = .icon
        XCTAssertNil(reading())
        model.armed = now
        XCTAssertNil(reading())
    }

    @MainActor func testMenuIconUsesWhiteStrokesOnTransparentBackground() throws {
        for symbol in ["flame", "waveform", "moon", "pause", "stop", "clock", "hourglass",
                       "checkmark.circle", "exclamationmark.triangle", "speaker.wave.2"] {
            let icon = MenuBarIcon.image(symbol: symbol, ring: nil)
            XCTAssertFalse(icon.isTemplate, symbol)
            XCTAssertEqual(icon.size, NSSize(width: 20, height: 20))
            XCTAssertTrue(icon === MenuBarIcon.image(symbol: symbol, ring: nil))
            let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 40,
                                                        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                        isPlanar: false, colorSpaceName: .deviceRGB,
                                                        bytesPerRow: 0, bitsPerPixel: 0))
            bitmap.size = icon.size
            let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            icon.draw(in: NSRect(origin: .zero, size: icon.size))
            NSGraphicsContext.restoreGraphicsState()
            var white = 0
            for y in 0..<40 {
                for x in 0..<40 {
                    let pixel = try XCTUnwrap(bitmap.colorAt(x: x, y: y))
                    if pixel.alphaComponent > 0.8 && min(pixel.redComponent, pixel.greenComponent, pixel.blueComponent) > 0.9 {
                        white += 1
                    }
                }
            }
            XCTAssertGreaterThan(white, 40, symbol)
            XCTAssertEqual(bitmap.colorAt(x: 0, y: 0)?.alphaComponent, 0, symbol)
            if symbol == "flame" {
                XCTAssertLessThan(white, 540, "The flame should stay hollow.")
            }
        }
    }

    @MainActor func testStatusSymbolsAreAvailableAndFollowTransportEvenInIconMode() {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        model.menuBarDisplay = .icon
        for (state, symbol) in [(PlaybackState.idle, "flame"), (.preparing, "hourglass"),
                                (.playing, "waveform"), (.pausing, "pause"), (.paused, "pause"),
                                (.stopping, "stop"), (.completed, "checkmark.circle"),
                                (.failed, "exclamationmark.triangle")] {
            model.state = state
            let status = model.menuBarStatus(elapsed: 0)
            XCTAssertEqual(status.symbol, symbol)
            XCTAssertNotNil(NSImage(systemSymbolName: symbol, accessibilityDescription: nil))
            XCTAssertFalse(status.label.isEmpty)
        }
        model.state = .playing
        for elapsed in [900, 1199, 3300, 3599, 4500] {
            XCTAssertEqual(model.menuBarStatus(elapsed: elapsed).symbol, "moon")
            XCTAssertEqual(model.menuBarStatus(elapsed: elapsed).label, model.t("Rest"))
        }
        for elapsed in [899, 1200, 3299, 3600] {
            XCTAssertEqual(model.menuBarStatus(elapsed: elapsed).symbol, "waveform")
        }
        model.settings.program = .pink
        XCTAssertEqual(model.menuBarStatus(elapsed: 900).symbol, "waveform")
        model.state = .idle
        model.armed = Date()
        XCTAssertEqual(model.menuBarStatus(elapsed: 0).symbol, "clock")
    }

    @MainActor func testOlderPreferencesAndRelaunch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SettingsStore(directory: directory)
        try store.saveUI(UIPreferences(language: "ja", appearance: "dark", needle: true))
        let model = AppModel(storage: store)
        XCTAssertEqual(model.menuBarDisplay, .remaining)
        model.menuBarDisplay = .progress
        model.shutdown()
        let restored = AppModel(storage: store)
        defer { restored.shutdown() }
        XCTAssertEqual(restored.menuBarDisplay, .progress)
        XCTAssertEqual(restored.language, "ja")
        XCTAssertEqual(restored.appearance, "dark")
        XCTAssertTrue(restored.needle)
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
        XCTAssertEqual(model.menuBarStatus(elapsed: 0).symbol, "moon")
        XCTAssertEqual(MenuBarReading(model: model, elapsed: 0, now: now.addingTimeInterval(1.2))?.value, "00:14:59")
        model.cancelSchedule()
        XCTAssertEqual(model.menuBarStatus(elapsed: 0).symbol, "flame")
        XCTAssertNil(MenuBarReading(model: model, elapsed: 0, now: now))
    }

    @MainActor func testCountdownOnlyTicksWhileArmed() {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        model.scheduleDisplay.now = .distantPast
        model.checkSchedule()
        XCTAssertEqual(model.scheduleDisplay.now, .distantPast)
        model.armed = Date().addingTimeInterval(600)
        model.checkSchedule()
        XCTAssertGreaterThan(model.scheduleDisplay.now, .distantPast)
        let last = model.scheduleDisplay.now
        model.cancelSchedule()
        model.checkSchedule()
        XCTAssertEqual(model.scheduleDisplay.now, last)
    }
}
