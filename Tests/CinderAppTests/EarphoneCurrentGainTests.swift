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

    @MainActor func testRepeatedOverwriteKeepsOnePresetEvenAtLibraryLimit() throws {
        let model = fixture()
        let directory = model.storage.directory
        defer { model.shutdown(); try? FileManager.default.removeItem(at: directory) }
        let store = GainPresetStore(directory: directory)
        var library = GainPresetLibrary()
        library.presets = (1...99).map { GainPreset(name: "Preset \($0)", gainDB: -30) }
        try store.save(library)
        model.loadGainPresets()
        try model.saveEarphone(id: nil, name: "Studio", targetMinutes: 60, captureSetup: true,
                               gain: .saveCurrent(name: "Desk"))
        let id = try XCTUnwrap(model.activeEarphone?.id)
        let preset = try XCTUnwrap(model.linkedGainPreset)
        let reset = model.resetGain
        for gain in [-22.5, -49.0] {
            model.setGain(gain)
            let review = try XCTUnwrap(model.gainOverwrite(for: id))
            XCTAssertFalse(review.needsConfirmation)
            XCTAssertNil(try model.saveEarphone(id: id, name: "Portable", targetMinutes: 90,
                                                 captureSetup: false, gain: .overwrite(review)))
            XCTAssertEqual(model.linkedGainPreset?.id, preset.id)
            XCTAssertEqual(model.linkedGainPreset?.name, preset.name)
            XCTAssertEqual(model.linkedGainPreset?.gainDB, gain)
            XCTAssertEqual(model.resetGain, reset)
            XCTAssertEqual(model.gainPresetLibrary.presets.count, 100)
            XCTAssertEqual(try store.load(), model.gainPresetLibrary)
        }
        XCTAssertEqual(Array(model.gainPresetLibrary.presets.dropLast()), library.presets)
        XCTAssertEqual(try SessionHistoryStore(directory: directory).load().earphones?.selected?.gainPresetID, preset.id)
    }

    @MainActor func testSharedAndDifferentOutputOverwritesRequireReviewAndPreserveLinks() throws {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        try model.saveEarphone(id: nil, name: "A", targetMinutes: 60, captureSetup: true, gain: .saveCurrent(name: "Desk"))
        let first = try XCTUnwrap(model.activeEarphone)
        let preset = try XCTUnwrap(model.linkedGainPreset)
        model.devices.append(OutputDevice(id: 2, uid: "other", name: "Desk DAC", transport: 0))
        model.selectedUID = "other"
        model.setGain(-43)
        let outputOnly = try XCTUnwrap(model.gainOverwrite(for: first.id))
        XCTAssertTrue(outputOnly.needsConfirmation)
        XCTAssertTrue(outputOnly.changesOutput)
        try model.saveEarphone(id: nil, name: "B", targetMinutes: 60, captureSetup: true, gain: .link(preset.id))
        let second = try XCTUnwrap(model.activeEarphone)
        let both = try XCTUnwrap(model.gainOverwrite(for: second.id))
        XCTAssertEqual(both.otherProfileIDs, [first.id])
        for language in ["ko", "en", "ja"] {
            model.language = language
            let message = model.overwriteMessage(for: both)
            XCTAssertTrue(message.contains(model.t("Shared gain preset warning")))
            XCTAssertTrue(message.contains(model.t("Replace saved output warning")))
            XCTAssertTrue(message.contains(GainPolicy.display(-38.25) + " → " + GainPolicy.display(-43)))
        }
        model.selectedUID = "usb"
        XCTAssertTrue(try XCTUnwrap(model.gainOverwrite(for: second.id)).needsConfirmation)
        model.selectedUID = "other"
        try model.saveEarphone(id: second.id, name: second.name, targetMinutes: 60,
                               captureSetup: false, gain: .overwrite(both))
        XCTAssertEqual(model.gainPresetLibrary.presets, [both.replacement])
        XCTAssertEqual(model.linkedGainPreset?.outputUID, "other")
        model.setGain(-55)
        XCTAssertEqual(model.selectEarphone(first.id)?.preset, both.replacement)
        XCTAssertEqual(model.settings.gainDB, -55)
    }

    @MainActor func testStaleOverwriteCannotReplaceOrRecreateAPreset() throws {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        XCTAssertNil(model.gainOverwrite(for: nil))
        try model.saveEarphone(id: nil, name: "A", targetMinutes: 60, captureSetup: true, gain: .saveCurrent(name: "Desk"))
        let id = try XCTUnwrap(model.activeEarphone?.id)
        model.setGain(-20)
        let review = try XCTUnwrap(model.gainOverwrite(for: id))
        func attempt() throws {
            try model.saveEarphone(id: id, name: "Changed", targetMinutes: 90, captureSetup: false, gain: .overwrite(review))
        }
        model.setGain(-40)
        XCTAssertThrowsError(try attempt())
        model.setGain(-20)
        model.selectedUID = ""
        XCTAssertThrowsError(try attempt())
        model.selectedUID = "usb"
        try model.saveEarphone(id: nil, name: "B", targetMinutes: 60, captureSetup: true, gain: .link(review.original.id))
        XCTAssertThrowsError(try attempt())
        model.deleteEarphone(try XCTUnwrap(model.activeEarphone?.id))
        model.selectEarphone(id)
        XCTAssertTrue(model.saveGainPreset(name: "Updated", replacing: review.original.id))
        XCTAssertThrowsError(try attempt())
        model.deleteGainPreset(try XCTUnwrap(model.gainPresetDeletion))
        XCTAssertThrowsError(try attempt())
        XCTAssertNil(model.gainOverwrite(for: id))
        XCTAssertEqual(model.activeEarphone?.name, "A")
        XCTAssertTrue(model.gainPresetLibrary.presets.isEmpty)
    }

    @MainActor func testOpenEditorCannotReuseAnotherProfilesGainAfterTerminalSwitch() throws {
        let model = fixture()
        defer { model.shutdown(); try? FileManager.default.removeItem(at: model.storage.directory) }
        try model.saveEarphone(id: nil, name: "First", targetMinutes: 60, captureSetup: true, gain: .saveCurrent(name: "Desk"))
        let first = try XCTUnwrap(model.activeEarphone)
        model.setGain(-52)
        try model.saveEarphone(id: nil, name: "Second", targetMinutes: 60, captureSetup: true, gain: .saveCurrent(name: "Quiet"))
        let editing = try XCTUnwrap(model.activeEarphone)
        let review = try XCTUnwrap(model.gainOverwrite(for: editing.id))
        let presets = model.gainPresetLibrary

        let reply = try model.controlBurnIn(.earphones(.select(first.id, first.name)))
        let offer = try JSONDecoder().decode(TerminalEarphones.Review.self, from: Data(reply.utf8))
        _ = try model.controlBurnIn(.earphones(.apply(offer)))
        XCTAssertNil(model.gainOverwrite(for: editing.id))
        for choice in [EarphoneGainChoice.overwrite(review), .saveCurrent(name: "New"), .link(nil)] {
            XCTAssertThrowsError(try model.saveEarphone(id: editing.id, name: editing.name, targetMinutes: 60,
                                                        captureSetup: false, gain: choice))
        }
        XCTAssertEqual(model.activeEarphone, first)
        XCTAssertEqual(model.gainPresetLibrary, presets)
        XCTAssertEqual(try GainPresetStore(directory: model.storage.directory).load(), presets)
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

    @MainActor func testFailedProfileWritesKeepTheSavedSelectionGainLimitAndCredit() throws {
        let model = fixture()
        let directory = model.storage.directory
        defer { model.shutdown(); try? FileManager.default.removeItem(at: directory) }
        let store = SessionHistoryStore(directory: directory)
        try model.saveEarphone(id: nil, name: "A", targetMinutes: 90, captureSetup: true)
        let first = try XCTUnwrap(model.activeEarphone)
        try model.saveEarphone(id: nil, name: "B", targetMinutes: 90, captureSetup: true, maximumGainDB: -53)
        let second = try XCTUnwrap(model.activeEarphone)
        model.beginSessionRecord()
        var snapshot = AudioSnapshot()
        snapshot.elapsed = 42
        snapshot.sound = 42
        model.finishSessionRecord(.stopped, snapshot: snapshot)
        model.historyWriter.flush()
        let saved = try store.load()
        XCTAssertEqual(saved.earphones?.selected?.signalSeconds, 42)

        let backup = directory.appendingPathComponent("before.json")
        try FileManager.default.moveItem(at: store.file, to: backup)
        try FileManager.default.createDirectory(at: store.file, withIntermediateDirectories: false)
        XCTAssertThrowsError(try model.saveEarphone(id: second.id, name: "B", targetMinutes: 90,
                                                    captureSetup: false, maximumGainDB: -30))
        XCTAssertThrowsError(try model.saveCheckResult(.init(verdict: .clear, note: ""), for: second.id))
        model.selectEarphone(first.id)
        XCTAssertNotNil(model.error)
        model.error = nil
        model.deleteEarphone(second.id)
        XCTAssertNotNil(model.error)
        model.historyWriter.flush()
        XCTAssertEqual(model.sessionHistory, saved)
        model.setGain(-30)
        XCTAssertEqual(model.settings.gainDB, -53)

        try FileManager.default.removeItem(at: store.file)
        try FileManager.default.moveItem(at: backup, to: store.file)
        model.selectEarphone(first.id)
        XCTAssertEqual(try store.load().earphones?.selectedID, first.id)
        XCTAssertEqual(model.earphones.profiles.first { $0.id == second.id }?.signalSeconds, 42)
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

    @MainActor func testSharedPresetDeletionRechecksLinksAndPreservesSessionCredit() throws {
        let model = fixture()
        let directory = model.storage.directory
        defer { model.shutdown(); try? FileManager.default.removeItem(at: directory) }
        try model.saveEarphone(id: nil, name: "A", targetMinutes: 60, captureSetup: true, gain: .saveCurrent(name: "Shared"))
        let preset = try XCTUnwrap(model.linkedGainPreset)
        model.beginSessionRecord()
        var snapshot = AudioSnapshot()
        snapshot.elapsed = 180
        snapshot.sound = 120.25
        model.finishSessionRecord(.stopped, snapshot: snapshot)
        try model.saveEarphone(id: nil, name: "B", targetMinutes: 60, captureSetup: true, gain: .link(preset.id))
        model.gainPresetSelection = preset.id
        model.setGain(-52)
        let reset = model.resetGain
        model.state = .playing
        XCTAssertNil(model.gainPresetDeletion)
        model.state = .idle
        let review = try XCTUnwrap(model.gainPresetDeletion)
        XCTAssertEqual(review.links.map(\.name), ["A", "B"])
        let selected = model.activeEarphone?.id
        let first = try XCTUnwrap(model.earphones.profiles.first)
        _ = try model.controlBurnIn(.earphones(.link(.init(first, selectedID: selected), nil)))
        model.deleteGainPreset(review)
        XCTAssertEqual(model.selectedGainPreset, preset)
        XCTAssertEqual(model.earphones.profiles.map(\.gainPresetID), [nil, preset.id])
        let unlinked = try XCTUnwrap(model.earphones.profiles.first)
        _ = try model.controlBurnIn(.earphones(.link(.init(unlinked, selectedID: selected), preset)))
        let records = model.sessionHistory.records
        model.deleteGainPreset(try XCTUnwrap(model.gainPresetDeletion))
        XCTAssertNil(model.selectedGainPreset)
        XCTAssertTrue(try GainPresetStore(directory: directory).load().presets.isEmpty)
        XCTAssertEqual(model.earphones.profiles.map(\.gainPresetID), [nil, nil])
        XCTAssertEqual(model.earphones.profiles.map(\.signalSeconds), [120.25, 0])
        XCTAssertEqual(model.activeEarphone?.id, selected)
        XCTAssertEqual(model.sessionHistory.records, records)
        XCTAssertEqual(try SessionHistoryStore(directory: directory).load(), model.sessionHistory)
        XCTAssertEqual(model.settings.gainDB, -52)
        XCTAssertEqual(model.resetGain, reset)
    }

    @MainActor func testDeletingLinkedPresetRestoresPresetIfHistoryWriteFails() throws {
        let model = fixture()
        let directory = model.storage.directory
        defer { model.shutdown(); try? FileManager.default.removeItem(at: directory) }
        try model.saveEarphone(id: nil, name: "A", targetMinutes: 60, captureSetup: true, gain: .saveCurrent(name: "USB"))
        let review = try XCTUnwrap(model.gainPresetDeletion)
        let original = model.sessionHistory
        model.historyWriter.flush()
        let file = SessionHistoryStore(directory: directory).file
        try FileManager.default.moveItem(at: file, to: directory.appendingPathComponent("original.json"))
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        model.deleteGainPreset(review)
        XCTAssertNotNil(model.error)
        XCTAssertEqual(model.sessionHistory, original)
        XCTAssertEqual(model.selectedGainPreset, review.preset)
        XCTAssertEqual(try GainPresetStore(directory: directory).load().presets, [review.preset])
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
