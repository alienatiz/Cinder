import AppKit
import SwiftUI
import XCTest
import CinderStorage
@testable import CinderApp

final class HeaderLayoutTests: XCTestCase {
    @MainActor func testThemeChangesKeepNavigationCenteredAndMounted() throws {
        _ = NSApplication.shared
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        try model.saveEarphone(id: nil, name: "Long earphone profile for layout checks", targetMinutes: 60, captureSetup: true)
        XCTAssertFalse(model.themes.isEmpty)
        model.needle = true
        model.settings.program = .fullCycle

        for (width, tab) in [(1180.0, 0), (1280.0, 3)] {
            let rect = CGRect(x: 0, y: 0, width: width, height: 740)
            let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
            defer { window.contentView = nil }
            model.tab = tab
            let host = NSHostingView(rootView: RootView(model: model).frame(width: rect.width, height: rect.height))
            window.contentView = host

            func navigation(in view: NSView) -> NSSegmentedControl? {
                if let control = view as? NSSegmentedControl, control.segmentCount == 4,
                   control.convert(control.bounds, to: host).midY < 72 { return control }
                for child in view.subviews {
                    if let control = navigation(in: child) { return control }
                }
                return nil
            }

            for language in ["ko", "en", "ja"] {
                model.language = language
                host.layoutSubtreeIfNeeded()
                let initial = try XCTUnwrap(navigation(in: host))
                for theme in model.themes.map(Optional.some) + [nil] {
                    model.customTheme = theme
                    host.layoutSubtreeIfNeeded()
                    let control = try XCTUnwrap(navigation(in: host))
                    let frame = control.convert(control.bounds, to: host)
                    let context = "\(language), \(theme?.id ?? "system"), \(width) pt"
                    XCTAssertTrue(initial === control, "Replaced navigation on theme change: \(context)")
                    XCTAssertEqual(frame.midX, rect.midX, accuracy: 1, context)
                    XCTAssertGreaterThan(frame.minX, rect.width / 4, context)
                    XCTAssertLessThan(frame.maxX, rect.width * 3 / 4, context)
                    XCTAssertEqual(control.selectedSegment, tab, context)
                    XCTAssertEqual(frame.midY, 36, accuracy: 2, context)
                    if tab == 0 {
                        model.error = "Output unavailable.\nSelect another device.\nTry again."
                        host.layoutSubtreeIfNeeded()
                        XCTAssertGreaterThanOrEqual(control.convert(control.bounds, to: host).minY, 8, context)
                        model.error = nil
                    }
                }
            }
        }
    }
}
