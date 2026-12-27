import AppKit
import SwiftUI
import XCTest
import CinderStorage
@testable import CinderApp

final class HeaderLayoutTests: XCTestCase {
    @MainActor func testThemeChangesKeepNavigationCenteredAndMounted() throws {
        let app = NSApplication.shared
        let originalAppearance = app.appearance
        defer { app.appearance = originalAppearance }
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
            let host = NSHostingView(rootView: RootView(model: model)
                .environment(\.legibilityWeight, tab == 0 ? .bold : .regular)
                .frame(width: rect.width, height: rect.height))
            window.contentView = host

            func navigation(in view: NSView) -> NSView? {
                guard view.convert(view.bounds, to: host).minY < 72 else { return nil }
                if #available(macOS 26, *) {
                    if let glass = view as? NSGlassEffectView {
                        XCTAssertNil(glass.tintColor)
                        XCTAssertEqual(glass.style, .regular)
                        if #available(macOS 27, *) {
                            let workspace = NSWorkspace.shared
                            XCTAssertEqual(glass.effectIsInteractive,
                                           !workspace.accessibilityDisplayShouldReduceMotion &&
                                           !workspace.accessibilityDisplayShouldReduceTransparency)
                        }
                        return glass
                    }
                } else if let picker = view as? NSSegmentedControl, picker.segmentCount == 4 {
                    return picker
                }
                return view.subviews.lazy.compactMap { navigation(in: $0) }.first
            }

            func containsPicker(_ view: NSView) -> Bool {
                guard view.convert(view.bounds, to: host).minY < 72 else { return false }
                return view is NSSegmentedControl || view.subviews.contains(where: containsPicker)
            }

            for language in ["ko", "en", "ja"] {
                model.language = language
                host.layoutSubtreeIfNeeded()
                let initial = try XCTUnwrap(navigation(in: host))
                for theme in model.themes.map(Optional.some) + [nil] {
                    model.chooseTheme(theme?.id ?? "system")
                    host.layoutSubtreeIfNeeded()
                    let control = try XCTUnwrap(navigation(in: host))
                    let frame = control.convert(control.bounds, to: host)
                    let context = "\(language), \(theme?.id ?? "system"), \(width) pt"
                    XCTAssertTrue(initial === control, "Replaced navigation on theme change: \(context)")
                    XCTAssertEqual(frame.midX, rect.midX, accuracy: 1, context)
                    XCTAssertGreaterThan(frame.minX, rect.width / 4, context)
                    XCTAssertLessThan(frame.maxX, rect.width * 3 / 4, context)
                    XCTAssertEqual(model.tab, tab, context)
                    if #available(macOS 26, *) {
                        XCTAssertFalse(containsPicker(host), "A second track would show through the glass: \(context)")
                        XCTAssertGreaterThanOrEqual(frame.height, 36, context)
                    } else {
                        XCTAssertEqual((control as? NSSegmentedControl)?.selectedSegment, tab, context)
                    }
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
