import XCTest
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class EarphoneGainConfirmationTests: XCTestCase {
    @MainActor private func fixture() throws -> AppModel {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: directory))
        model.devices = [OutputDevice(id: 1, uid: "usb", name: "Desk DAC", transport: 0),
                         OutputDevice(id: 2, uid: "other", name: "Desk DAC", transport: 0)]
        model.selectedUID = "usb"
        model.setGain(-16)
        XCTAssertTrue(model.saveGainPreset(name: "Studio"))
        let preset = try XCTUnwrap(model.selectedGainPreset)
        model.setGain(-42)
        model.saveGainDefault()
        model.gainPresetSelection = ""
        let created = try model.saveEarphone(id: nil, name: "IEM", targetMinutes: 60,
                                             captureSetup: true, gainPresetID: preset.id)
        XCTAssertEqual(created?.preset, preset)
        XCTAssertEqual(model.settings.gainDB, -42)
        return model
    }

    @MainActor func testSameDACRequiresConsentAndKeepingGainKeepsTheNewProfile() throws {
        let model = try fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        let id = try XCTUnwrap(model.activeEarphone?.id)
        XCTAssertNil(try model.saveEarphone(id: nil, name: "Other", targetMinutes: 60, captureSetup: true))
        let review = try XCTUnwrap(model.selectEarphone(id))
        XCTAssertEqual(model.activeEarphone?.id, id)
        XCTAssertEqual(review.earphone?.id, id)
        XCTAssertEqual(review.output.uid, review.preset.outputUID)
        for language in ["en", "ko", "ja"] {
            model.language = language
            let message = model.gainConfirmationMessage(for: review)
            for value in ["IEM", "Studio", "Desk DAC", GainPolicy.display(-42) + " → " + GainPolicy.display(-16)] {
                XCTAssertTrue(message.contains(value))
            }
            XCTAssertFalse(message.contains(model.t("Saved with a different output. Check the volume before applying.")))
        }
        XCTAssertNil(model.selectEarphone(id))
        XCTAssertNil(model.selectedGainPreset)
        model.applyEarphoneSetup()
        XCTAssertEqual(model.settings.gainDB, -42)
        XCTAssertEqual(model.activeEarphone?.id, id)
        model.confirmGainPreset(try XCTUnwrap(model.earphoneGainConfirmation))
        XCTAssertEqual(model.settings.gainDB, -16)
        XCTAssertEqual(model.selectedGainPreset, review.preset)
        XCTAssertEqual(model.resetGain, -42)
        XCTAssertEqual(try model.storage.load().gainDB, -42)
        XCTAssertEqual(model.state, .idle)
        XCTAssertNil(model.armed)
        XCTAssertNil(model.selectEarphone(nil))
        XCTAssertNil(model.selectEarphone(id)) // Already at the linked gain.
    }

    @MainActor func testEditingTheLinkAsksOnlyForANewGainAndIncludesOutputWarnings() throws {
        let model = try fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        let profile = try XCTUnwrap(model.activeEarphone)
        XCTAssertNil(try model.saveEarphone(id: profile.id, name: "Renamed", targetMinutes: 90,
                                            captureSetup: true, gainPresetID: profile.gainPresetID))
        model.selectedUID = "other"
        model.setGain(-55)
        XCTAssertTrue(model.saveGainPreset(name: "Quiet"))
        let quiet = try XCTUnwrap(model.selectedGainPreset)
        model.selectedUID = "usb"
        model.setGain(-42)
        let changed = try XCTUnwrap(model.saveEarphone(id: profile.id, name: "Renamed", targetMinutes: 90,
                                                       captureSetup: false, gainPresetID: quiet.id))
        let warning = model.t("Saved with a different output. Check the volume before applying.")
        XCTAssertTrue(model.gainConfirmationMessage(for: changed).contains(warning))
        XCTAssertEqual(model.settings.gainDB, -42)
        model.gainPresetLibrary.presets[1].outputUID = nil
        let unknown = try XCTUnwrap(model.earphoneGainConfirmation)
        XCTAssertTrue(model.gainConfirmationMessage(for: unknown).contains(
            model.t("The original output is unknown. Check the volume before applying.")))
        model.confirmGainPreset(unknown)
        XCTAssertEqual(model.settings.gainDB, -55)
        XCTAssertEqual(model.selectedUID, "usb")
    }

    @MainActor func testRejectsStaleReviewAfterProfileOutputGainLockOrPresetChange() throws {
        let model = try fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        let first = try XCTUnwrap(model.earphoneGainConfirmation)
        let second = try XCTUnwrap(model.saveEarphone(id: nil, name: "Second", targetMinutes: 90,
                                                      captureSetup: true, gainPresetID: first.preset.id))
        model.confirmGainPreset(first)
        XCTAssertEqual(model.settings.gainDB, -42)
        model.selectedUID = "other"
        model.confirmGainPreset(second)
        XCTAssertEqual(model.settings.gainDB, -42)
        model.selectedUID = "usb"
        model.setGain(-36)
        model.confirmGainPreset(second)
        XCTAssertEqual(model.settings.gainDB, -36)
        model.setGain(-42)
        model.armed = Date().addingTimeInterval(300)
        model.confirmGainPreset(second)
        XCTAssertEqual(model.settings.gainDB, -42)
        model.armed = nil
        model.gainPresetLibrary.presets[0].gainDB = -3
        model.confirmGainPreset(second)
        XCTAssertEqual(model.settings.gainDB, -42)
        model.devices = []
        XCTAssertNil(model.selectEarphone(first.earphone?.id))
        XCTAssertNil(model.earphoneGainConfirmation)
        model.devices = [first.output]
        let updated = try XCTUnwrap(model.earphoneGainConfirmation)
        model.gainPresetLibrary.presets.removeAll()
        model.confirmGainPreset(updated)
        XCTAssertNil(model.earphoneGainConfirmation)
        XCTAssertEqual(model.settings.gainDB, -42)
    }
}
