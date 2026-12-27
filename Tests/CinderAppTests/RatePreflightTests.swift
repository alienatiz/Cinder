import SwiftUI
import XCTest
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class RatePreflightTests: XCTestCase {
    @MainActor private func fixture(_ body: (AppModel) throws -> Void) rethrows {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.devices = [OutputDevice(id: 0, uid: "usb", name: "USB DAC", transport: 0)]
        model.selectedUID = "usb"
        model.settings.program = .pink
        try body(model)
    }

    @MainActor private func setRate(_ rate: Double?, on model: AppModel) {
        model.outputDetails = OutputDeviceDetails(manufacturer: nil, sampleRate: rate, outputChannels: 2,
                                                 availableSampleRates: [44100...768000])
        model.outputRate = rate ?? 0
    }

    @MainActor func testInvalidRateBlocksAllStartsWithoutWritingARecord() {
        fixture { model in
            for rate in [Double.nan, .infinity, -1, 0, 8000, 1_536_000] {
                setRate(rate, on: model)
                XCTAssertFalse(model.canStart)
                XCTAssertFalse(model.canCheckOutput)
                model.runOutputChecks(OutputCheck.earphoneChecks)
                XCTAssertFalse(model.checkingOutput)
                model.setSchedule()
                XCTAssertNil(model.armed)
                model.start()
                XCTAssertEqual(model.error, model.t("Unsupported device rate"))
                XCTAssertEqual(model.state, .idle)
                XCTAssertNil(model.sessionRecorder)
                XCTAssertTrue(model.sessionHistory.records.isEmpty)
            }
        }
    }

    @MainActor func testRateChangesWhileScheduledCancelTheRunBeforeAudioStarts() {
        fixture { model in
            setRate(384000, on: model)
            model.settings.keepAwake = false
            model.setSchedule()
            XCTAssertNotNil(model.armed)
            setRate(8000, on: model)
            model.armed = Date().addingTimeInterval(-1)
            model.checkSchedule()
            XCTAssertNil(model.armed)
            XCTAssertNil(model.repeatAnchor)
            XCTAssertNil(model.sessionRecorder)
            XCTAssertEqual(model.state, .failed)
            XCTAssertFalse(model.canStart)
        }
    }

    @MainActor func testCompatibilityFollowsTheSelectedDeviceAndLocksDuringPlayback() {
        fixture { model in
            setRate(384000, on: model)
            XCTAssertFalse(model.compatibility)
            XCTAssertEqual(model.outputPlan?.render, 384000)
            model.setCompatibility(true)
            XCTAssertEqual(model.musicOutputRate, 192000)
            XCTAssertEqual(model.outputPlan?.device, 384000)
            XCTAssertEqual(model.outputPlan?.render, 192000)
            XCTAssertEqual(model.deviceRateText, AppModel.sampleRateText(384000))
            XCTAssertTrue(model.canStart)
            model.state = .playing
            model.setCompatibility(false)
            XCTAssertTrue(model.compatibility)
            model.state = .idle
            for language in ["en", "ko", "ja"] {
                model.language = language
                for scheme in [ColorScheme.light, .dark] {
                    let host = NSHostingView(rootView: RateStatus(model: model).environment(\.colorScheme, scheme))
                    XCTAssertLessThanOrEqual(host.fittingSize.width, 480)
                    XCTAssertLessThanOrEqual(host.fittingSize.height, 40)
                }
            }
            model.selectedUID = ""
            XCTAssertFalse(model.compatibility)
            XCTAssertNil(model.outputPlan)
            model.selectedUID = "usb"
            setRate(768000, on: model)
            XCTAssertTrue(model.canCheckOutput)
            XCTAssertEqual(model.outputPlan?.render, 384000)
            XCTAssertEqual(model.outputPlan?.converted, true)
            setRate(48000, on: model)
            model.setCompatibility(true)
            XCTAssertFalse(model.compatibility)
            XCTAssertEqual(model.outputPlan?.render, 48000)
        }
    }

    @MainActor func testKnownAndUnreportedRatesInAllLanguages() {
        fixture { model in
            for rate: Double? in [nil, 48000, 352800, 384000, 8000] {
                setRate(rate, on: model)
                XCTAssertEqual(model.canStart, rate != 8000)
                XCTAssertEqual(model.canCheckOutput, rate != 8000)
                for language in ["en", "ko", "ja"] {
                    model.language = language
                    let host = NSHostingView(rootView: RateStatus(model: model).frame(width: 480))
                    XCTAssertLessThanOrEqual(host.fittingSize.height, 48)
                    XCTAssertNotEqual(model.t("Matched rate help"), "Matched rate help")
                }
            }
        }
    }
}
