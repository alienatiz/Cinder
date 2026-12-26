import XCTest
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class EarphoneGainLinkTests: XCTestCase {
    func testProfileWithoutPresetStillDecodes() throws {
        let profile = EarphoneProfile(name: "Portable", targetMinutes: 60, settings: SessionSettings())
        let data = try JSONEncoder().encode(profile)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("gainPresetID"))
        XCTAssertEqual(try JSONDecoder().decode(EarphoneProfile.self, from: data), profile)
    }

    @MainActor func testLinkSurvivesRelaunchAndFollowsOnlyTheOriginalPreset() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let storage = SettingsStore(directory: directory)
        let first = AppModel(storage: storage)
        let dac = OutputDevice(id: 1, uid: "dac", name: "Desk", transport: 0)
        first.devices = [dac]
        first.selectedUID = dac.uid
        first.setGain(-15)
        XCTAssertTrue(first.saveGainPreset(name: "Portable"))
        let presetID = try XCTUnwrap(first.selectedGainPreset?.id)
        first.setGain(-42)
        try first.saveEarphone(id: nil, name: "A", targetMinutes: 60, captureSetup: true, gainPresetID: presetID)
        let id = try XCTUnwrap(first.activeEarphone?.id)
        first.applyEarphoneSetup()
        XCTAssertEqual(first.settings.gainDB, -42)
        first.shutdown()

        let model = AppModel(storage: storage)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: directory) }
        model.devices = [dac]
        model.selectedUID = dac.uid
        XCTAssertEqual(model.activeEarphone?.gainPresetID, presetID)
        XCTAssertEqual(model.linkedGainPreset?.gainDB, -15)
        model.setGain(-24)
        XCTAssertTrue(model.saveGainPreset(name: "Renamed", replacing: presetID))
        XCTAssertEqual(model.linkedGainPreset?.gainDB, -24)
        model.deleteGainPreset()
        XCTAssertTrue(model.saveGainPreset(name: "Renamed"))
        XCTAssertNil(model.linkedGainPreset)
        XCTAssertEqual(model.activeEarphone?.gainPresetID, presetID)
        try model.saveEarphone(id: id, name: "A", targetMinutes: 90, captureSetup: false, gainPresetID: nil)
        XCTAssertNil(model.activeEarphone?.gainPresetID)
        XCTAssertThrowsError(try model.saveEarphone(id: id, name: "A", targetMinutes: 120,
                                                    captureSetup: false, gainPresetID: presetID))
        XCTAssertEqual(model.activeEarphone?.targetMinutes, 90)
    }
}
