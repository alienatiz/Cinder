import SwiftUI
import XCTest
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class EarphoneCheckTests: XCTestCase {
    @MainActor func testSequenceRequiresStereoAndCannotCreditBurnInOrCompleteOnCancel() async throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.devices = [OutputDevice(id: 0, uid: "test", name: "DAC", transport: 0)]
        model.selectedUID = "test"
        try model.saveEarphone(id: nil, name: "A", targetMinutes: 30, captureSetup: true, maximumGainDB: -44)
        model.outputDetails = OutputDeviceDetails(manufacturer: nil, sampleRate: 48000, outputChannels: 1, availableSampleRates: [])
        model.runOutputChecks(OutputCheck.earphoneChecks)
        XCTAssertFalse(model.checkingOutput)
        model.outputDetails = OutputDeviceDetails(manufacturer: nil, sampleRate: 48000, outputChannels: 2, availableSampleRates: [])
        let original = model.activeEarphone
        model.runOutputChecks(OutputCheck.earphoneChecks) { XCTFail("Cancelled check completed") }
        XCTAssertTrue(model.isLocked)
        XCTAssertEqual(model.outputCheckSeconds, 30)
        XCTAssertTrue(model.playbackStatus.hasSuffix("0:30"))
        XCTAssertEqual(CompactClock(model: model, now: .now).progress, 0)
        XCTAssertEqual(model.outputCheck, .alternate)
        model.stop()
        await Task.yield()
        XCTAssertFalse(model.isLocked)
        XCTAssertEqual(model.activeEarphone, original)
        XCTAssertTrue(model.sessionHistory.records.isEmpty)
    }

    @MainActor func testLatestCheckBelongsToSelectedProfileAndFitsAllLanguages() throws {
        _ = NSApplication.shared
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        try model.saveEarphone(id: nil, name: String(repeating: "가", count: 64), targetMinutes: 30,
                               captureSetup: true, maximumGainDB: -42)
        let id = try XCTUnwrap(model.activeEarphone?.id)
        let result = EarphoneCheckResult(verdict: .recheck, note: "  Left bass  ")
        XCTAssertThrowsError(try model.saveCheckResult(result, for: UUID()))
        XCTAssertThrowsError(try model.saveCheckResult(.init(verdict: .clear, note: String(repeating: "x", count: 241)), for: id))
        try model.saveCheckResult(.init(verdict: .clear, note: ""), for: id)
        try model.saveCheckResult(result, for: id)
        model.historyWriter.flush()
        let history = try SessionHistoryStore(directory: store.directory).load()
        XCTAssertEqual(history.earphones?.selected?.lastCheck?.note, "Left bass")
        XCTAssertEqual(history.earphones?.selected?.lastCheck?.verdict, .recheck)
        XCTAssertEqual(history.earphones?.selected?.maximumGainDB, -42)
        XCTAssertEqual(history.earphones?.selected?.signalSeconds, 0)
        XCTAssertTrue(history.records.isEmpty)
        for language in ["en", "ko", "ja"] {
            model.language = language
            for scheme in [ColorScheme.light, .dark] {
                let host = NSHostingView(rootView: EarphoneCheckView(model: model).environment(\.colorScheme, scheme))
                XCTAssertLessThanOrEqual(host.fittingSize.width, 560)
                XCTAssertLessThanOrEqual(host.fittingSize.height, 640)
            }
        }
    }
}
