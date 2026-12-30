import AppKit
import SwiftUI
import Combine
import XCTest
import CinderStorage
@testable import CinderApp

final class ThemeSwitchTests: XCTestCase {
    @MainActor func testSavedBuiltInThemeUsesCurrentColorsWithoutReplacingCustomColors() throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }

        for id in ["cinder-dark", "cinder-light", "high-contrast"] {
            let current = try XCTUnwrap(model.themes.first { $0.id == id })
            var previous = current
            previous.colors["selection.background"] = "#123456"
            var saved = ThemeState(choice: id, theme: previous, audiophile: true, inactiveCustomTheme: previous)
            saved.restorePalette(from: model.themes)
            XCTAssertEqual(saved.theme?.colors, current.colors)
            XCTAssertEqual(saved.customPalette?.colors, previous.colors)
            XCTAssertTrue(saved.audiophile)

            // Imported palettes may have the same identifier as a built-in theme.
            var imported = ThemeState(choice: "custom", theme: previous, audiophile: false)
            imported.restorePalette(from: model.themes)
            XCTAssertEqual(imported.theme?.colors, previous.colors)
        }
    }

    @MainActor func testCustomColorsRemainSelectableAfterSwitchingAndRelaunching() throws {
        let app = NSApplication.shared
        let original = app.appearance
        defer { app.appearance = original }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SettingsStore(directory: directory)
        let first = AppModel(storage: store, terminal: true)
        first.chooseTheme("cinder-light")
        first.editColor("#335577")
        first.persistTheme()
        first.shutdown()

        let second = AppModel(storage: store, terminal: true)
        XCTAssertEqual(second.themeState.choice, "custom")
        second.chooseTheme("high-contrast")
        XCTAssertEqual(second.customTheme?.id, "high-contrast")
        second.chooseTheme("system")
        XCTAssertNil(second.customTheme)
        second.persistTheme()
        second.shutdown()

        let restored = AppModel(storage: store, terminal: true)
        defer { restored.shutdown() }
        XCTAssertNil(restored.customTheme)
        restored.chooseTheme("custom")
        XCTAssertEqual(restored.themeState.choice, "custom")
        XCTAssertEqual(restored.customTheme?.colors["accent"], "#335577")
        restored.editColor("#123456")
        restored.chooseTheme("cinder-dark")
        restored.chooseTheme("custom")
        XCTAssertEqual(restored.customTheme?.colors["accent"], "#123456")
    }

    @MainActor func testSystemAccentsAndExportMatchBothAppearancesWithoutRecoloringCustomThemes() throws {
        let app = NSApplication.shared
        let original = app.appearance
        defer { app.appearance = original }
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        for scheme in [ColorScheme.light, .dark] {
            let dark = scheme == .dark
            let accent = dark ? "#66B2FF" : "#005DBB"
            let button = dark ? "#0C70D6" : "#005DBB"
            XCTAssertEqual(Color.playbackAccent(nil, scheme), Color(hex: accent))
            XCTAssertEqual(Color.meterFill(nil, scheme), Color(hex: accent))
            XCTAssertEqual(Color.systemButtonBackground(scheme), button)
            model.chooseTheme(dark ? "dark" : "light")
            XCTAssertNil(model.customTheme)
            let exported = try XCTUnwrap(model.effectiveTheme)
            try exported.validate()
            XCTAssertEqual(exported.id, dark ? "system-dark" : "system-light")
            XCTAssertEqual(exported.colors["accent"], accent)
            XCTAssertEqual(exported.colors["meter.fill"], accent)
            XCTAssertEqual(exported.colors["selection.background"], button)
            XCTAssertEqual(exported.colors["selection.foreground"], "#FFFFFF")
        }
        model.chooseTheme("system")
        let followsDark = app.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        XCTAssertEqual(model.effectiveTheme?.colors["accent"], followsDark ? "#66B2FF" : "#005DBB")
        model.chooseTheme("cinder-dark")
        XCTAssertEqual(model.customTheme?.colors["selection.background"], "#943D00")
        XCTAssertEqual(model.customTheme?.colors["selection.foreground"], "#FFFFFF")
        XCTAssertEqual(Color.playbackAccent(model.customTheme, .dark), Color(hex: "#F0B561"))
        XCTAssertEqual(Color.meterFill(model.customTheme, .dark), Color(hex: "#F0B561"))
        model.chooseTheme("cinder-light")
        XCTAssertEqual(model.customTheme?.colors["selection.background"], "#702C00")
        XCTAssertEqual(model.customTheme?.colors["selection.foreground"], "#FFFFFF")
        XCTAssertEqual(Color.playbackAccent(model.customTheme, .light), Color(hex: "#9A4300"))
        XCTAssertEqual(Color.meterFill(model.customTheme, .light), Color(hex: "#9A4300"))
        model.colorToken = "meter.fill"
        model.editColor("#337755")
        XCTAssertEqual(Color.meterFill(model.customTheme, .light), Color(hex: "#337755"))
        XCTAssertEqual(Color.playbackAccent(model.customTheme, .light), Color(hex: "#9A4300"))
    }

    @MainActor func testSecondaryLabelsFollowCustomAndHighContrastColors() {
        let app = NSApplication.shared
        let original = app.appearance
        defer { app.appearance = original }
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        for (id, hex) in [("cinder-dark", "#BAC7D5"), ("cinder-light", "#475569"), ("high-contrast", "#DDDDDD")] {
            model.chooseTheme(id)
            XCTAssertEqual(model.secondaryText, Color(hex: hex))
        }
        model.colorToken = "text.secondary"
        model.editColor("#AABBCC")
        XCTAssertEqual(model.secondaryText, Color(hex: "#AABBCC"))
        model.chooseTheme("system")
        XCTAssertEqual(model.secondaryText, Color.primary.opacity(0.76))
    }

    @MainActor func testLegacyCustomPlaybackColorsLeaveSavedPaletteAndEditedButtonsIntact() throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        for (id, fill, text) in [("cinder-dark", "#F0B561", "#17212B"), ("cinder-light", "#9A4300", "#FFFFFF")] {
            let current = try XCTUnwrap(model.themes.first { $0.id == id })
            var edited = current
            edited.id = "custom"
            edited.colors["accent"] = "#58DAC0"
            edited.colors["selection.background"] = fill
            edited.colors["selection.foreground"] = text
            let display = edited.playbackTheme(from: model.themes)
            XCTAssertEqual(display.colors["selection.background"], current.colors["selection.background"])
            XCTAssertEqual(display.colors["selection.foreground"], current.colors["selection.foreground"])
            XCTAssertEqual(display.colors["accent"], "#58DAC0")
            XCTAssertEqual(edited.colors["selection.background"], fill)
            XCTAssertEqual(edited.colors["selection.foreground"], text)

            for token in ["selection.background", "selection.foreground", "window.background"] {
                var distinct = edited
                distinct.colors[token] = "#335577"
                XCTAssertEqual(distinct.playbackTheme(from: model.themes).colors, distinct.colors)
            }
            edited.id = "imported"
            XCTAssertEqual(edited.playbackTheme(from: model.themes).colors, edited.colors)
        }
    }

    @MainActor func testButtonSizesStayFixedAcrossThemes() {
        _ = NSApplication.shared
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }

        model.state = .playing
        defer { model.state = .idle }
        XCTAssertTrue(model.themes.contains { $0.id == "high-contrast" })
        for language in ["ko", "en", "ja"] {
            model.language = language
            var reference: [CGSize]?
            for choice in ["light", "dark"] + model.themes.map(\.id) {
                let theme = model.themes.first { $0.id == choice }
                let dark = theme?.prefersDark ?? (choice == "dark")
                let scheme: ColorScheme = dark ? .dark : .light
                func measure(_ view: some View) -> CGSize {
                    NSHostingView(rootView: view.buttonStyle(PlaybackButtonStyle())
                        .environment(\.cinderTheme, theme)
                        .environment(\.colorScheme, scheme)).fittingSize
                }
                let controls = PlaybackButtons(model: model)
                let enabled = measure(controls.environment(\.controlActiveState, .key))
                XCTAssertEqual(measure(controls.environment(\.controlActiveState, .inactive)), enabled, choice)
                XCTAssertEqual(measure(controls.disabled(true)), enabled, choice)
                let sizes = [
                    measure(Button(model.t("Gain Presets")) {}),
                    measure(CompactPlayerButton(model: model)),
                    enabled,
                    measure(MusicButtons(model: model, transport: model.musicTransport, compact: true))
                ]
                if let reference {
                    XCTAssertEqual(sizes, reference, "\(language) \(choice)")
                } else {
                    reference = sizes
                }
            }
        }
    }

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
