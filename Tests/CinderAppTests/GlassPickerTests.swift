import AppKit
import SwiftUI
import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp

final class GlassPickerTests: XCTestCase {
    @MainActor func testMeterSwitchStaysMountedWhenTheDisplayChanges() throws {
        guard #available(macOS 26, *) else { return }
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: .init(directory: directory))
        defer { model.shutdown(); try? FileManager.default.removeItem(at: directory) }
        for detailed in [false, true] {
            let host = NSHostingView(rootView: DigitalOutputView(model: model, detailed: detailed).frame(width: 530))
            host.frame.size = host.fittingSize
            host.layoutSubtreeIfNeeded()
            let picker = try XCTUnwrap(glass(in: host, id: "meter-display"))
            let size = picker.bounds.size
            for spectrum in [true, false] {
                model.showsSpectrum = spectrum
                host.layoutSubtreeIfNeeded()
                XCTAssertTrue(picker === glass(in: host, id: "meter-display"))
                XCTAssertEqual(picker.bounds.size, size)
            }
        }
    }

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

    @MainActor func testBoostLevelMenuFitsBothPanelsWithAnEarphoneLimit() throws {
        _ = NSApplication.shared
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.state = .idle; model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        for limit in [-54.0, -58, -59] {
            model.state = .idle
            try model.saveEarphone(id: model.activeEarphone?.id, name: "IEM", targetMinutes: 60,
                                   captureSetup: false, maximumGainDB: limit)
            model.state = .paused
            model.setBoost(BandBoost(.treble, db: 6))
            XCTAssertEqual(model.boost.db, Int(limit - GainPolicy.minimum))
            XCTAssertLessThanOrEqual(model.settings.gainDB + Double(model.boost.db), limit)
            for language in ["ko", "en", "ja"] {
                model.language = language
                let control = NSHostingView(rootView: BandBoostControl(model: model))
                XCTAssertLessThanOrEqual(control.fittingSize.width, 530 - 2 * 18, language)
                for detailed in [false, true] {
                    let panel = DigitalOutputView(model: model, detailed: detailed)
                    let ideal = NSHostingView(rootView: panel).fittingSize
                    let narrow = NSHostingView(rootView: panel.frame(width: 530)).fittingSize
                    // The meter explanation in Output may wrap to a second line.
                    XCTAssertLessThanOrEqual(narrow.height - ideal.height, detailed ? 18 : 0, language)
                }
            }
        }
    }

    @MainActor func testBoostGlassFollowsPlaybackOnBothOutputPanels() throws {
        guard #available(macOS 27, *) else { return }
        _ = NSApplication.shared
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        let workspace = NSWorkspace.shared
        let effects = !workspace.accessibilityDisplayShouldReduceMotion &&
                      !workspace.accessibilityDisplayShouldReduceTransparency
        for detailed in [false, true] {
            let host = NSHostingView(rootView: DigitalOutputView(model: model, detailed: detailed).frame(width: 530))
            host.frame.size = host.fittingSize
            for state in [PlaybackState.idle, .playing, .paused, .stopping] {
                model.state = state
                host.layoutSubtreeIfNeeded()
                let picker = try XCTUnwrap(glass(in: host, id: "band-boost"))
                XCTAssertEqual(picker.effectIsInteractive, effects && (state == .playing || state == .paused))
            }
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
