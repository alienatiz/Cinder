import AppKit
import SwiftUI
import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp

final class DurationLayoutTests: XCTestCase {
    @MainActor func testSessionPlanFitsQuickPlayInEveryLanguage() {
        _ = NSApplication.shared
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        let host = NSHostingView(rootView: PlaybackPlanView(model: model).fixedSize())
        for language in ["ko", "en", "ja"] {
            model.language = language
            for mode in PlaybackPlan.Mode.allCases {
                model.selectPlanMode(mode)
                host.layoutSubtreeIfNeeded()
                XCTAssertLessThanOrEqual(host.fittingSize.width, 500, "\(language) \(mode)")
            }
        }
    }

    @MainActor func testDurationButtonsFitNarrowMenuAndKeepFullHourField() {
        _ = NSApplication.shared
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        for language in ["ko", "en", "ja"] {
            model.language = language
            for minutes in [0, 59, PlaybackDuration.maximumMinutes] {
                let host = NSHostingView(rootView: DurationFields(minutes: .constant(minutes), model: model))
                let size = host.fittingSize
                XCTAssertLessThanOrEqual(size.width, 340 - 2 * 18, language)
                XCTAssertGreaterThanOrEqual(size.height, 30, language)
                XCTAssertLessThanOrEqual(size.height, 74, language)
            }
        }
    }
}
