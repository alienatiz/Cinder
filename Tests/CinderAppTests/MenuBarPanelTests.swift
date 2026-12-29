import SwiftUI
import XCTest
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class MenuBarPanelTests: XCTestCase {
    @MainActor func testLivePanelFitsWithProgressAndGapMarkerAcrossAppearances() {
        let app = NSApplication.shared
        let original = app.appearance
        defer { app.appearance = original }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: directory), terminal: true)
        defer {
            model.sessionRecorder = nil
            model.shutdown()
            try? FileManager.default.removeItem(at: directory)
        }
        model.applyMinutes(999 * 60)
        model.settings.program = .fullCycle
        model.beginSessionRecord()
        model.state = .playing
        model.snapshot.elapsed = 901
        for language in ["en", "ko", "ja"] {
            model.language = language
            for theme in ["light", "dark", "cinder-light", "cinder-dark", "high-contrast"] {
                model.chooseTheme(theme)
                for focus in [ControlActiveState.key, .inactive] {
                    let panel = MenuBarStatusView(model: model)
                        .environment(\.controlActiveState, focus)
                    let size = NSHostingView(rootView: panel).fittingSize
                    XCTAssertEqual(size.width, 356, accuracy: 1)
                    XCTAssertLessThan(size.height, 600)
                    XCTAssertEqual(model.snapshot.elapsed, 901)
                    XCTAssertEqual(model.state, .playing)
                }
            }
        }
    }

    @MainActor func testMusicPanelFitsWhileIdleAndAdvancing() {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: directory))
        defer { model.shutdown(); try? FileManager.default.removeItem(at: directory) }
        model.chooseMusicControls(true)
        let player = model.musicTransport
        let title = String(repeating: "Long music file name ", count: 12)
        player.setQueue([.init(title: title, path: "/missing.wav")], selected: 0)
        for advancing in [false, true] {
            player.select(0, autoplay: advancing)
            for language in ["en", "ko", "ja"] {
                model.language = language
                for theme in [nil, model.themes.last] {
                    model.chooseTheme(theme?.id ?? "system")
                    let host = NSHostingView(rootView: MenuBarStatusView(model: model))
                    XCTAssertEqual(host.fittingSize.width, 356, accuracy: 1)
                    XCTAssertLessThan(host.fittingSize.height, 420)
                    let buttons = NSHostingView(rootView: MusicButtons(model: model, transport: player, compact: true))
                    XCTAssertLessThanOrEqual(buttons.fittingSize.width, 320)
                }
            }
        }
    }

    @MainActor func testQuickPlayLiteFitsWithLongNamesAndSplitSessions() throws {
        let app = NSApplication.shared
        let originalAppearance = app.appearance
        defer { app.appearance = originalAppearance }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: directory))
        defer { model.shutdown(); try? FileManager.default.removeItem(at: directory) }
        let output = "Reference USB DAC • Audio Interface 384 kHz / Line Out (USB-01)"
        model.devices = [OutputDevice(id: 0, uid: "test", name: output, transport: 0)]
        model.selectedUID = "test"
        try model.saveEarphone(id: nil, name: "Studio in-ear monitors – Balanced", targetMinutes: 2400, captureSetup: true)
        let plan = PlaybackPlan(mode: .split40, sessionMinutes: 120, restMinutes: 15)
        model.settings.playbackPlan = plan
        let settings = model.settings
        @MainActor func check(_ stage: String) {
            let host = NSHostingView(rootView: MenuBarStatusView(model: model))
            let size = host.fittingSize
            XCTAssertEqual(size.width, 356, accuracy: 1, stage)
            XCTAssertLessThan(size.height, 600, "\(model.language) \(stage)")
            XCTAssertEqual(model.settings, settings)
            XCTAssertEqual(model.selectedUID, "test")
        }
        for language in ["en", "ko", "ja"] {
            model.language = language
            for theme in [nil, model.themes.last] {
                model.chooseTheme(theme?.id ?? "system")
                model.state = .idle
                model.planRun = nil
                model.snapshot = AudioSnapshot()
                check("ready")
                model.planRun = try PlaybackPlanRun(plan: plan, customMinutes: 60, program: .fullCycle)
                model.state = .playing
                model.snapshot.elapsed = 707
                model.setBoost(BandBoost(.bass, db: 3))
                check("playing")
                model.state = .paused
                check("paused")
                model.state = .completed
                model.planRun?.finishSession(at: Date())
                model.armed = model.planRun?.nextStart
                check("resting")
                model.cancelSchedule()
                model.armed = Date().addingTimeInterval(90000)
                check("scheduled")
                model.cancelSchedule()
            }
        }
    }
}
