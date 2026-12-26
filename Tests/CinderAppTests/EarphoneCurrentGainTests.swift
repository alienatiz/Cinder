import XCTest
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class EarphoneCurrentGainTests: XCTestCase {
    func testSuggestedNameSkipsTakenSuffixesAndFullLibraryRejectsNewPreset() throws {
        var library = GainPresetLibrary()
        library.presets = [GainPreset(name: "IEM", gainDB: -30), GainPreset(name: "IEM (2)", gainDB: -32)]
        XCTAssertEqual(library.availableName(forEarphone: "iem"), "iem (3)")
        library.presets += (3...100).map { GainPreset(name: "Preset \($0)", gainDB: -25) }
        try library.validate()
        XCTAssertThrowsError(try library.adding(GainPreset(name: "New", gainDB: -41)))
    }

    @MainActor private func fixture() -> AppModel {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: directory))
        model.devices = [OutputDevice(id: 1, uid: "usb", name: "Desk DAC", transport: 0)]
        model.selectedUID = "usb"
        model.setGain(-38.25)
        return model
    }

    @MainActor func testNewProfileCreatesAndLinksCurrentGainWithoutApplyingOrChangingDefault() throws {
        let model = fixture()
        let directory = model.storage.directory
        defer { model.shutdown(); try? FileManager.default.removeItem(at: directory) }
        let reset = model.resetGain
        XCTAssertNil(try model.saveEarphone(id: nil, name: "  Studio  ", targetMinutes: 30,
                                             captureSetup: true, gain: .saveCurrent(name: "")))
        let saved = try XCTUnwrap(model.linkedGainPreset)
        XCTAssertEqual(saved.name, "Studio")
        XCTAssertEqual(saved.gainDB, -38.25)
        XCTAssertEqual(saved.outputUID, "usb")
        XCTAssertEqual(saved.outputName, "Desk DAC")
        XCTAssertEqual(model.selectedGainPreset, saved)
        XCTAssertEqual(model.settings.gainDB, -38.25)
        XCTAssertEqual(model.resetGain, reset)
        XCTAssertEqual(model.state, .idle)
        XCTAssertEqual(try GainPresetStore(directory: directory).load().presets, [saved])
        XCTAssertEqual(try SessionHistoryStore(directory: directory).load().earphones?.selected?.gainPresetID, saved.id)
        let profile = try XCTUnwrap(model.activeEarphone)
        model.selectEarphone(nil)
        model.setGain(-51)
        XCTAssertEqual(model.selectEarphone(profile.id)?.preset, saved)
        XCTAssertEqual(model.settings.gainDB, -51)
    }

    @MainActor func testEditPreservesSharedPresetProgressAndSetup() throws {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        XCTAssertTrue(model.saveGainPreset(name: "studio"))
        let shared = try XCTUnwrap(model.selectedGainPreset)
        try model.saveEarphone(id: nil, name: "Other", targetMinutes: 30, captureSetup: true, gain: .link(shared.id))
        try model.saveEarphone(id: nil, name: "Studio", targetMinutes: 60, captureSetup: true, gain: .link(shared.id))
        let profile = try XCTUnwrap(model.activeEarphone)
        model.beginSessionRecord()
        var snapshot = AudioSnapshot()
        snapshot.elapsed = 45
        snapshot.sound = 35
        model.finishSessionRecord(.stopped, snapshot: snapshot)
        model.settings.program = .sweep
        model.setGain(-19)
        try model.saveEarphone(id: profile.id, name: profile.name, targetMinutes: 90,
                               captureSetup: false, gain: .saveCurrent(name: " "))
        XCTAssertEqual(model.linkedGainPreset?.name, "Studio (2)")
        XCTAssertEqual(model.linkedGainPreset?.gainDB, -19)
        XCTAssertEqual(model.gainPresetLibrary.presets.first, shared)
        XCTAssertEqual(model.earphones.profiles.first?.gainPresetID, shared.id)
        XCTAssertEqual(model.activeEarphone?.signalSeconds, 35)
        XCTAssertEqual(model.activeEarphone?.setup, profile.setup)
        XCTAssertEqual(model.activeEarphone?.targetMinutes, 90)
        XCTAssertEqual(try SessionHistoryStore(directory: model.storage.directory).load(), model.sessionHistory)
        try model.saveEarphone(id: profile.id, name: profile.name, targetMinutes: 90,
                               captureSetup: false, gain: .saveCurrent(name: "  Quiet  "))
        XCTAssertEqual(model.linkedGainPreset?.name, "Quiet")
    }

    @MainActor func testInvalidEditsDoNotChangeEitherLibrary() throws {
        let model = fixture()
        let directory = model.storage.directory
        defer { model.shutdown(); try? FileManager.default.removeItem(at: directory) }
        try model.saveEarphone(id: nil, name: "Desk", targetMinutes: 60, captureSetup: true, gain: .saveCurrent(name: "A"))
        let presets = model.gainPresetLibrary
        let history = model.sessionHistory
        let selection = model.gainPresetSelection
        func save(_ name: String = "B", _ preset: String = "") throws {
            try model.saveEarphone(id: nil, name: name, targetMinutes: 90, captureSetup: true, gain: .saveCurrent(name: preset))
        }
        XCTAssertThrowsError(try save("desk"))
        XCTAssertThrowsError(try save("B", "a"))
        XCTAssertThrowsError(try save("B", String(repeating: "x", count: 81)))
        model.armed = Date().addingTimeInterval(300)
        XCTAssertThrowsError(try save())
        model.armed = nil
        model.devices = []
        XCTAssertThrowsError(try save())
        XCTAssertEqual(model.gainPresetLibrary, presets)
        XCTAssertEqual(model.gainPresetSelection, selection)
        XCTAssertEqual(model.sessionHistory, history)
        XCTAssertEqual(try GainPresetStore(directory: directory).load(), presets)
        XCTAssertEqual(try SessionHistoryStore(directory: directory).load(), history)
    }

    @MainActor func testFailedHistoryWriteRestoresPreviousGainLibrary() throws {
        let model = fixture()
        let directory = model.storage.directory
        defer { model.shutdown(); try? FileManager.default.removeItem(at: directory) }
        XCTAssertTrue(model.saveGainPreset(name: "Original"))
        let original = model.gainPresetLibrary
        let history = SessionHistoryStore(directory: directory)
        try FileManager.default.createDirectory(at: history.file, withIntermediateDirectories: true)
        XCTAssertThrowsError(try model.saveEarphone(id: nil, name: "IEM", targetMinutes: 90,
                                                    captureSetup: true, gain: .saveCurrent(name: "")))
        XCTAssertEqual(try GainPresetStore(directory: directory).load(), original)
        XCTAssertEqual(model.gainPresetLibrary, original)
        XCTAssertNil(model.activeEarphone)
    }

    @MainActor func testChangedPresetFileIsPreservedAndProfileIsNotWritten() throws {
        let model = fixture()
        let directory = model.storage.directory
        defer { model.shutdown(); try? FileManager.default.removeItem(at: directory) }
        let store = GainPresetStore(directory: directory)
        var external = GainPresetLibrary()
        try external.upsert(GainPreset(name: "Other", gainDB: -21))
        try store.save(external)
        XCTAssertThrowsError(try model.saveEarphone(id: nil, name: "IEM", targetMinutes: 90,
                                                    captureSetup: true, gain: .saveCurrent(name: "")))
        XCTAssertEqual(try store.load(), external)
        XCTAssertNil(model.activeEarphone)
        XCTAssertNil(try SessionHistoryStore(directory: directory).load().earphones)
    }
}
