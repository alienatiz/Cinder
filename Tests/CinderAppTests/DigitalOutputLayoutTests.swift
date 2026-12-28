import SwiftUI
import XCTest
import CinderStorage
@testable import CinderApp

final class DigitalOutputLayoutTests: XCTestCase {
    @MainActor func testMeterSwitchKeepsPanelHeightForBarsAndNeedles() {
        _ = NSApplication.shared
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        for language in ["ko", "en", "ja"] {
            model.language = language
            for detailed in [false, true] {
                var systemHeight: CGFloat?
                for theme in [nil] + model.themes.map(Optional.some) {
                    model.themeState = ThemeState(choice: "system", theme: theme, audiophile: true)
                    let host = NSHostingView(rootView: DigitalOutputView(model: model, detailed: detailed)
                        .buttonStyle(PlaybackButtonStyle())
                        .environment(\.cinderTheme, theme)
                        .frame(width: 554).fixedSize(horizontal: false, vertical: true))
                    func height(spectrum: Bool, needle: Bool) -> CGFloat {
                        model.needle = needle
                        model.showsSpectrum = spectrum
                        host.layoutSubtreeIfNeeded()
                        return host.fittingSize.height
                    }
                    let reference = height(spectrum: true, needle: false)
                    let context = "\(language) \(theme?.id ?? "system") \(detailed)"
                    XCTAssertGreaterThan(reference, 100, context)
                    if let systemHeight {
                        XCTAssertEqual(reference, systemHeight, accuracy: 0.1, context)
                    } else {
                        systemHeight = reference
                    }
                    XCTAssertEqual(height(spectrum: false, needle: false), reference, accuracy: 0.1, context)
                    XCTAssertEqual(height(spectrum: false, needle: true), reference, accuracy: 0.1, context)
                    XCTAssertEqual(height(spectrum: true, needle: true), reference, accuracy: 0.1, context)
                }
            }
        }
    }
}
