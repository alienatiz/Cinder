import AppKit
import SwiftUI
import XCTest
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class InfoHintTests: XCTestCase {
    @MainActor func testLocalizedHelpRemainsAvailableWhileControlsAreLocked() throws {
        _ = NSApplication.shared
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.devices = []
        model.state = .paused
        model.outputDetails = OutputDeviceDetails(manufacturer: nil, sampleRate: 48000, outputChannels: 1, availableSampleRates: [])
        XCTAssertTrue(model.isLocked)
        XCTAssertTrue(model.gainControlsDisabled)

        let rect = CGRect(x: 0, y: 0, width: 1180, height: 740)
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        defer { window.contentView = nil }
        func tag(in view: NSView, for text: String) -> NSView? {
            if view.toolTip?.hasPrefix(text) == true { return view }
            for child in view.subviews {
                if let match = tag(in: child, for: text) { return match }
            }
            return nil
        }

        func check(_ screen: some View, keys: [String]) throws {
            let host = NSHostingView(rootView: screen.frame(width: rect.width, height: rect.height))
            window.contentView = host
            for language in ["ko", "en", "ja"] {
                model.language = language
                host.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                for key in keys {
                    let text = model.t(key)
                    XCTAssertNotEqual(text, key)
                    let target = try XCTUnwrap(tag(in: host, for: text), "\(language) \(key)")
                    XCTAssertGreaterThanOrEqual(target.bounds.width, 28)
                    XCTAssertGreaterThanOrEqual(target.bounds.height, key == "Stereo check help" ? 12 : 28)
                }
            }
        }

        try check(SettingsView(model: model), keys: ["Cycle help", "About Cinder help"])
        try check(DigitalOutputView(model: model, detailed: true), keys: ["Gain help", "Band boost help"])
        try check(OutputCheckOptions(model: model) {}, keys: ["Stereo check help"])
    }
}
