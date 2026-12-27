import AppKit
import SwiftUI
import XCTest
@testable import CinderApp

final class GlassPickerTests: XCTestCase {
    @MainActor func testCompactPickerKeepsItsWidthAndRespectsDisabledState() throws {
        guard #available(macOS 26, *) else { return }
        _ = NSApplication.shared
        let titles = ["Short", "A longer label", "Last"]
        var width: CGFloat?
        for selection in titles {
            let picker = GlassSegmentedPicker(label: "Test", id: "test", values: titles,
                                              selection: .constant(selection)) { $0 }
            let host = NSHostingView(rootView: picker.disabled(true))
            host.frame.size = host.fittingSize
            host.layoutSubtreeIfNeeded()
            let glass = try XCTUnwrap(glass(in: host, id: "test"))
            XCTAssertEqual(glass.bounds.height, 30)
            XCTAssertEqual(glass.cornerRadius, 15)
            if let width { XCTAssertEqual(glass.bounds.width, width) }
            width = glass.bounds.width
            if #available(macOS 27, *) { XCTAssertFalse(glass.effectIsInteractive) }
        }
    }

    @available(macOS 26, *)
    @MainActor private func glass(in view: NSView, id: String) -> NSGlassEffectView? {
        if let glass = view as? NSGlassEffectView, glass.identifier?.rawValue == id { return glass }
        for child in view.subviews {
            if let found = glass(in: child, id: id) { return found }
        }
        return nil
    }
}
