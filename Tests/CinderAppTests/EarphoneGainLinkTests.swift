import XCTest
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class EarphoneGainLinkTests: XCTestCase {
    @MainActor func testOutputCannotSilentlyOverwriteASharedPreset() throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.devices = [OutputDevice(id: 1, uid: "dac", name: "Desk", transport: 0)]
        model.selectedUID = "dac"
        model.setGain(-40)
        try model.saveEarphone(id: nil, name: "A", targetMinutes: 60, captureSetup: true, gain: .saveCurrent(name: "Shared"))
        let preset = try XCTUnwrap(model.linkedGainPreset)
        try model.saveEarphone(id: nil, name: "B", targetMinutes: 60, captureSetup: true, gain: .link(preset.id))
        model.gainPresetSelection = preset.id
        model.setGain(-54)
        XCTAssertFalse(model.saveGainPreset(name: preset.name, replacing: preset.id))
        XCTAssertEqual(model.linkedGainPreset, preset)
        XCTAssertEqual(try GainPresetStore(directory: store.directory).load().presets, [preset])
        let review = try XCTUnwrap(model.outputGainOverwrite)
        XCTAssertTrue(review.needsConfirmation)
        XCTAssertEqual(review.links.map(\.name), ["A", "B"])
        XCTAssertTrue(model.overwriteMessage(for: review).contains("A, B"))
        model.setGain(-53)
        XCTAssertFalse(model.saveGainPreset(name: preset.name, replacing: preset.id, confirming: review))
        model.setGain(-54)
        let first = try XCTUnwrap(model.earphones.profiles.first)
        let choice = TerminalEarphones.Choice(first, selectedID: model.activeEarphone?.id)
        _ = try model.controlBurnIn(.earphones(.link(choice, nil)))
        XCTAssertFalse(model.saveGainPreset(name: preset.name, replacing: preset.id, confirming: review))
        XCTAssertEqual(model.linkedGainPreset, preset)
        let unlinked = try XCTUnwrap(model.earphones.profiles.first)
        let current = TerminalEarphones.Choice(unlinked, selectedID: model.activeEarphone?.id)
        _ = try model.controlBurnIn(.earphones(.link(current, preset)))
        let confirmed = try XCTUnwrap(model.outputGainOverwrite)
        XCTAssertTrue(model.saveGainPreset(name: preset.name, replacing: preset.id, confirming: confirmed))
        XCTAssertEqual(model.linkedGainPreset?.gainDB, -54)
        XCTAssertEqual(model.earphones.profiles.map(\.gainPresetID), [preset.id, preset.id])
        XCTAssertEqual(try GainPresetStore(directory: store.directory).load().presets.count, 1)
    }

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
        try first.saveEarphone(id: nil, name: "A", targetMinutes: 60, captureSetup: true, gain: .link(presetID))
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
        model.deleteGainPreset(try XCTUnwrap(model.gainPresetDeletion))
        XCTAssertNil(model.activeEarphone?.gainPresetID)
        XCTAssertTrue(model.saveGainPreset(name: "Renamed"))
        XCTAssertNil(model.linkedGainPreset)
        XCTAssertNil(model.activeEarphone?.gainPresetID)
        try model.saveEarphone(id: id, name: "A", targetMinutes: 90, captureSetup: false, gain: .link(nil))
        XCTAssertNil(model.activeEarphone?.gainPresetID)
        XCTAssertThrowsError(try model.saveEarphone(id: id, name: "A", targetMinutes: 120,
                                                    captureSetup: false, gain: .link(presetID)))
        XCTAssertEqual(model.activeEarphone?.targetMinutes, 90)
    }
}
