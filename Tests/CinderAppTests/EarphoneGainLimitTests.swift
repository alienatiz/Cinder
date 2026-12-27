import XCTest
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class EarphoneGainLimitTests: XCTestCase {
    @MainActor func testProfileCeilingFollowsSelectionPresetsBoostAndReload() throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let model = AppModel(storage: store)
        model.devices = [OutputDevice(id: 1, uid: "DAC", name: "USB", transport: 0)]
        model.selectedUID = "DAC"
        model.setGain(-12)
        model.saveGainDefault()
        XCTAssertTrue(model.saveGainPreset(name: "Headphones"))
        let preset = try XCTUnwrap(model.selectedGainPreset)
        try model.saveEarphone(id: nil, name: "IEM", targetMinutes: 60, captureSetup: true,
                               gain: .link(preset.id), maximumGainDB: -40)
        let id = try XCTUnwrap(model.activeEarphone?.id)
        XCTAssertEqual(model.settings.gainDB, -40)
        model.setGain(-48)
        let review = try XCTUnwrap(model.earphoneGainConfirmation)
        XCTAssertTrue(model.gainConfirmationMessage(for: review).contains(GainPolicy.display(-40)))
        model.confirmGainPreset(review)
        XCTAssertEqual(model.settings.gainDB, -40)
        XCTAssertEqual(model.linkedGainPreset?.gainDB, -12)
        model.state = .playing
        model.setBoost(BandBoost(.bass, db: 6))
        XCTAssertEqual(model.settings.gainDB, -46)
        model.resetAppGain()
        model.adjustGain(2)
        XCTAssertEqual(model.settings.gainDB, -46)
        model.setBoost(BandBoost())
        XCTAssertEqual(model.settings.gainDB, -46)
        model.state = .idle
        model.selectEarphone(nil)
        XCTAssertEqual(model.settings.gainDB, -46)
        model.resetAppGain()
        XCTAssertEqual(model.settings.gainDB, -12)
        model.selectEarphone(id)
        XCTAssertEqual(model.settings.gainDB, -40)
        XCTAssertThrowsError(try model.saveEarphone(id: id, name: "IEM", targetMinutes: 60,
                                                   captureSetup: false, maximumGainDB: -61))
        model.shutdown()

        let next = AppModel(storage: store)
        defer { next.shutdown() }
        XCTAssertEqual(next.settings.gainDB, -40)
        XCTAssertEqual(next.settings.resetGainDB, -12)
        try next.saveEarphone(id: id, name: "IEM", targetMinutes: 60, captureSetup: false, maximumGainDB: -60)
        next.state = .playing
        next.setBoost(BandBoost(.bass, db: 6))
        XCTAssertEqual(next.boost.band, .off)
        XCTAssertEqual(next.settings.gainDB, -60)
    }
}
