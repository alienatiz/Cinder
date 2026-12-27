import AppKit
import Combine
import XCTest
import CinderStorage
@testable import CinderApp

final class ThemeSwitchTests: XCTestCase {
    @MainActor func testSwitchPublishesOnceAndWindowsFollowTheApplication() {
        let app = NSApplication.shared
        let originalAppearance = app.appearance
        defer { app.appearance = originalAppearance }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: directory))
        defer { model.shutdown(); try? FileManager.default.removeItem(at: directory) }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 120),
                              styleMask: .titled, backing: .buffered, defer: false)
        var updates = 0
        let subscription = model.objectWillChange.sink { updates += 1 }
        defer { subscription.cancel() }
        let choices: [(String, NSAppearance.Name?)] = [
            ("dark", .darkAqua), ("cinder-dark", .darkAqua), ("high-contrast", .darkAqua),
            ("cinder-light", .aqua), ("light", .aqua), ("system", nil)
        ]
        for (choice, expected) in choices {
            updates = 0
            model.chooseTheme(choice)
            XCTAssertEqual(updates, 1, choice)
            XCTAssertEqual(model.themeState.choice, choice)
            XCTAssertEqual(app.appearance?.name, expected, choice)
            XCTAssertNil(window.appearance, choice)
            XCTAssertEqual(window.effectiveAppearance.name, app.effectiveAppearance.name, choice)
            model.chooseTheme(choice)
            XCTAssertEqual(updates, 1, choice)
        }
    }

    @MainActor func testEditedPaletteRestoresAppearanceAndAudioDetailsAfterRelaunch() {
        let app = NSApplication.shared
        let originalAppearance = app.appearance
        defer { app.appearance = originalAppearance }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = SettingsStore(directory: directory)
        let model = AppModel(storage: store)
        model.audiophile = true
        model.chooseTheme("cinder-light")
        model.colorToken = "window.background"
        model.editColor("#123456")
        XCTAssertEqual(app.appearance?.name, .darkAqua)
        model.shutdown()

        let restored = AppModel(storage: store)
        defer { restored.shutdown(); try? FileManager.default.removeItem(at: directory) }
        XCTAssertEqual(restored.themeState.choice, "custom")
        XCTAssertEqual(restored.appearance, "dark")
        XCTAssertEqual(restored.customTheme?.colors["window.background"], "#123456")
        XCTAssertTrue(restored.audiophile)
        restored.chooseTheme("system")
        XCTAssertNil(restored.customTheme)
        XCTAssertNil(app.appearance)
    }
}
