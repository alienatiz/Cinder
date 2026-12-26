import XCTest
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class GainPresetConfirmationTests: XCTestCase {
    @MainActor private func fixture() -> AppModel {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: directory))
        model.devices = [OutputDevice(id: 1, uid: "first", name: "USB DAC", transport: 0),
                         OutputDevice(id: 2, uid: "second", name: "USB DAC", transport: 0)]
        model.selectedUID = "first"
        model.setGain(-24.5)
        model.saveGainDefault()
        model.setGain(-10)
        XCTAssertTrue(model.saveGainPreset(name: "Desk"))
        model.setGain(-40)
        model.selectedUID = "second"
        return model
    }

    @MainActor func testDifferentOutputWithSameNameDoesNotApplyWithoutApproval() throws {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        let review = try XCTUnwrap(model.applyGainPreset())
        XCTAssertEqual(model.settings.gainDB, -40)
        XCTAssertEqual(model.resetGain, -24.5)
        XCTAssertEqual(try model.storage.load().gainDB, -24.5)

        XCTAssertEqual(review.output.uid, "second")
        XCTAssertEqual(review.preset.outputUID, "first")
        XCTAssertEqual(review.currentGain, -40)
        // A dismissed prompt grants no permission to a later application.
        let second = try XCTUnwrap(model.applyGainPreset())
        XCTAssertEqual(model.settings.gainDB, -40)
        model.confirmGainPreset(second)
        XCTAssertEqual(model.settings.gainDB, -10)
        XCTAssertEqual(model.resetGain, -24.5)
        XCTAssertEqual(model.selectedGainPreset?.outputUID, "first")
        XCTAssertEqual(try model.storage.load().gainDB, -24.5)
    }

    @MainActor func testSameOutputUidAppliesImmediatelyEvenAfterRename() {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        model.devices = [OutputDevice(id: 4, uid: "first", name: "Renamed DAC", transport: 0)]
        model.selectedUID = "first"
        XCTAssertNil(model.applyGainPreset())
        XCTAssertEqual(model.settings.gainDB, -10)
        XCTAssertEqual(model.resetGain, -24.5)
    }

    @MainActor func testConfirmationExpiresWhenOutputPresetGainOrPlaybackLockChanges() throws {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        let review = try XCTUnwrap(model.applyGainPreset())
        model.selectedUID = "first"
        model.confirmGainPreset(review)
        XCTAssertEqual(model.settings.gainDB, -40)
        model.selectedUID = "second"
        model.state = .preparing
        model.confirmGainPreset(review)
        XCTAssertNil(model.applyGainPreset())
        XCTAssertEqual(model.settings.gainDB, -40)
        model.state = .playing
        model.setGain(-42)
        model.confirmGainPreset(review)
        XCTAssertEqual(model.settings.gainDB, -42)
        model.setGain(-40)
        model.gainPresetLibrary.presets[0].gainDB = -3
        model.confirmGainPreset(review)
        XCTAssertEqual(model.settings.gainDB, -40)
        let other = try XCTUnwrap(model.applyGainPreset())
        model.devices = []
        model.confirmGainPreset(other)
        XCTAssertNil(model.applyGainPreset())
        XCTAssertEqual(model.settings.gainDB, -40)
    }

    @MainActor func testLegacyOutputAndGainDecreaseRequireReviewInEveryLanguage() throws {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        model.gainPresetLibrary.presets[0].outputUID = nil
        model.gainPresetLibrary.presets[0].outputName = nil
        model.gainPresetLibrary.presets[0].gainDB = -51.25
        for language in ["ko", "en", "ja"] {
            model.language = language
            let review = try XCTUnwrap(model.applyGainPreset())
            let message = GainPresetView(model: model).confirmationMessage(for: review)
            XCTAssertTrue(message.contains(model.t("Unknown output")))
            XCTAssertTrue(message.contains("USB DAC"))
            XCTAssertTrue(message.contains("Desk"))
            XCTAssertTrue(message.contains(GainPolicy.display(-40) + " → " + GainPolicy.display(-51.25)))
            XCTAssertEqual(model.settings.gainDB, -40)
        }
        model.confirmGainPreset(try XCTUnwrap(model.applyGainPreset()))
        XCTAssertEqual(model.settings.gainDB, -51.25)
    }
}
