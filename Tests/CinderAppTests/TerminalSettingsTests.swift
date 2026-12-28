import SwiftUI
import XCTest
import CinderStorage
@testable import CinderApp

final class TerminalSettingsTests: XCTestCase {
    @MainActor func testTerminalPanelFitsSmallestWindow() throws {
        _ = NSApplication.shared
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.state = .paused
        model.snapshot.elapsed = 321
        let registration = TerminalRegistration(home: store.directory, executable: URL(fileURLWithPath: "/bin/echo"))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 850, height: 536),
                              styleMask: .borderless, backing: .buffered, defer: false)
        defer { window.contentView = nil }
        for registered in [false, true] {
            if registered { try registration.register() }
            XCTAssertEqual(registration.status, registered ? .registered : .available)
            for language in ["en", "ko", "ja"] {
                model.language = language
                for scheme in [ColorScheme.light, .dark] {
                    let host = NSHostingView(rootView: TerminalSettingsView(model: model, registration: registration)
                        .environment(\.colorScheme, scheme)
                        .buttonStyle(PlaybackButtonStyle())
                        .frame(width: 850).fixedSize(horizontal: false, vertical: true))
                    window.contentView = host
                    host.layoutSubtreeIfNeeded()
                    XCTAssertGreaterThan(host.fittingSize.height, 100)
                    XCTAssertLessThanOrEqual(host.fittingSize.height, 536, language)
                }
            }
        }
        XCTAssertEqual(model.state, .paused)
        XCTAssertEqual(model.snapshot.elapsed, 321)
    }
}
