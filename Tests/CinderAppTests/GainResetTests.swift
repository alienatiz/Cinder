import XCTest
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class GainResetTests: XCTestCase {
    @MainActor private func fixture() -> AppModel {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: directory))
        model.devices = [OutputDevice(id: 1, uid: "dac", name: "Test DAC", transport: 0)]
        model.selectedUID = "dac"
        return model
    }

    @MainActor func testStepButtonsPreserveFractionalGainAndRespectLimitsAndLocks() {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        model.setGain(-23.75)
        model.adjustGain(-1)
        XCTAssertEqual(model.settings.gainDB, -24.75)
        model.adjustGain(2)
        XCTAssertEqual(model.settings.gainDB, -22.75)
        model.armed = Date().addingTimeInterval(60)
        model.adjustGain(1)
        XCTAssertEqual(model.settings.gainDB, -22.75)
        model.armed = nil
        model.setGain(-0.25)
        model.adjustGain(1)
        XCTAssertEqual(model.settings.gainDB, 0)
        model.setGain(-59.75)
        model.adjustGain(-2)
        XCTAssertEqual(model.settings.gainDB, -60)
        model.selectedUID = ""
        model.adjustGain(2)
        XCTAssertEqual(model.settings.gainDB, -60)
        XCTAssertNil(model.settings.resetGainDB)
    }

    @MainActor func testResetWithNoSavedDefaultUsesInitialGainWithoutSaving() throws {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        for language in ["ko", "en", "ja"] {
            model.language = language
            model.setGain(-42)
            model.resetAppGain()
            XCTAssertEqual(model.settings.gainDB, -30)
            XCTAssertTrue(model.resetGainDescription.contains(GainPolicy.display(-30)))
            XCTAssertNil(model.settings.resetGainDB)
        }
        XCTAssertNil(try model.storage.load().resetGainDB)
    }

    @MainActor func testResetRespectsSavedZeroAndFractionalGainAfterReload() throws {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        for value in [0.0, -22.75, -60] {
            model.setGain(value)
            model.saveGainDefault()
            model.settings = try model.storage.load()
            model.setGain(-42)
            model.resetAppGain()
            XCTAssertEqual(model.settings.gainDB, value)
            XCTAssertEqual(model.settings.resetGainDB, value)
        }
    }

    @MainActor func testApplyingPresetsLeavesResetTargetAlone() async throws {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        model.setGain(-12)
        XCTAssertTrue(model.saveGainPreset(name: "Local"))
        model.setGain(-40)
        model.applyGainPreset()
        XCTAssertEqual(model.settings.gainDB, -12)
        model.resetAppGain()
        XCTAssertEqual(model.settings.gainDB, -30)
        XCTAssertNil(model.settings.resetGainDB)

        model.setGain(-32.5)
        model.saveGainDefault()
        var playback = model.currentPreset()
        playback.settings.gain_db = -15
        playback.settings.music_source = .preset
        model.applyPreset(playback)
        await model.libraryTask?.value
        XCTAssertEqual(model.settings.gainDB, -15)
        model.resetAppGain()
        XCTAssertEqual(model.settings.gainDB, -32.5)
        model.applyGainPreset()
        model.resetAppGain()
        XCTAssertEqual(model.settings.gainDB, -32.5)
        XCTAssertEqual(try model.storage.load().resetGainDB, -32.5)
    }
}
