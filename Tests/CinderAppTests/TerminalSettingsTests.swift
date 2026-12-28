import SwiftUI
import XCTest
import CinderStorage
@testable import CinderApp

final class TerminalSettingsTests: XCTestCase {
    @MainActor func testTerminalPanelFitsSmallestWindow() {
        _ = NSApplication.shared
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.state = .paused
        model.snapshot.elapsed = 321
        for language in ["en", "ko", "ja"] {
            model.language = language
            for scheme in [ColorScheme.light, .dark] {
                let host = NSHostingView(rootView: TerminalSettingsView(model: model)
                    .environment(\.colorScheme, scheme)
                    .buttonStyle(PlaybackButtonStyle())
                    .frame(width: 850).fixedSize(horizontal: false, vertical: true))
                host.layoutSubtreeIfNeeded()
                XCTAssertGreaterThan(host.fittingSize.height, 100)
                XCTAssertLessThanOrEqual(host.fittingSize.height, 536, language)
            }
        }
        XCTAssertEqual(model.state, .paused)
        XCTAssertEqual(model.snapshot.elapsed, 321)
    }
}
