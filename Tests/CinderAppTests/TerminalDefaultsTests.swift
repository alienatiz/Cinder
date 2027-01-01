import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp
@testable import CinderPlatform

final class TerminalDefaultsTests: XCTestCase {
    private let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    private let dac = OutputDevice(id: 0, uid: "usb", name: "USB DAC", transport: 0)
    private let other = OutputDevice(id: 1, uid: "speaker", name: "Speakers", transport: 0)
    private let options = ["--minutes", "540"]

    override func tearDown() {
        try? FileManager.default.removeItem(at: store.directory)
        super.tearDown()
    }

    @MainActor func testUnreadableSessionCannotStartOrOverwriteSavedGain() throws {
        var saved = SessionSettings()
        saved.gainDB = -58
        saved.keepAwake = false
        saved.program = .pink
        try store.save(saved)
        let file = store.directory.appendingPathComponent("swift-session-v1.json")
        let original = try Data(contentsOf: file)
        let plan = try TerminalPlan(options + ["--device", dac.name])
        for broken in [Data(original.dropLast()), Data(repeating: 32, count: 65536)] {
            try broken.write(to: file)
            let model = AppModel(storage: store, terminal: true)
            defer { model.shutdown() }
            model.devices = [dac]
            model.selectedUID = dac.uid
            model.error = nil
            XCTAssertFalse(model.canStart)
            XCTAssertFalse(model.canCheckOutput)
            XCTAssertThrowsError(try model.checkQuickReadiness())
            XCTAssertThrowsError(try plan.configure(model))
            let issue = try XCTUnwrap(model.startIssue)
            model.scheduleDate = Date().addingTimeInterval(3600)
            model.setSchedule()
            XCTAssertNil(model.armed)
            XCTAssertEqual(model.error, issue)
            model.error = nil
            model.save()
            XCTAssertEqual(model.error, issue)
            XCTAssertEqual(try Data(contentsOf: file), broken)
            try original.write(to: file)
            model.saveGainDefault()
            model.savePlanPreference()
            model.saveMusicPreference()
            model.save()
            XCTAssertEqual(try Data(contentsOf: file), original)
        }
        let restored = AppModel(storage: store, terminal: true)
        defer { restored.shutdown() }
        restored.devices = [dac]
        restored.selectedUID = dac.uid
        XCTAssertTrue(restored.canStart)
        XCTAssertEqual(restored.settings.gainDB, -58)
        restored.setGain(-56)
        restored.save()
        XCTAssertEqual(try store.load().gainDB, -56)
        let damaged = Data(original.dropLast())
        try damaged.write(to: file)
        restored.save()
        XCTAssertFalse(restored.canStart)
        XCTAssertEqual(try Data(contentsOf: file), damaged)
    }

    @MainActor func testCommandsShareSavedDeviceProfileAndConfirmedGain() throws {
        let preset = GainPreset(name: "Low", gainDB: -48, outputUID: dac.uid, outputName: dac.name)
        try GainPresetStore(directory: store.directory).save(GainPresetLibrary().adding(preset))
        var iem = EarphoneProfile(name: "My IEM", targetMinutes: 60, settings: SessionSettings())
        iem.gainPresetID = preset.id
        iem.maximumGainDB = -40
        var history = SessionHistory()
        history.earphones = EarphoneLibrary()
        try history.earphones?.save(iem)
        history.earphones?.selectedID = nil
        try SessionHistoryStore(directory: store.directory).save(history)
        let confirm = TerminalInput(read: { "yes" }, write: { _ in })
        try CinderEntry.setDAC([dac.name], input: confirm, store: store) { [other, dac] }
        try CinderEntry.setIEM([iem.name], input: confirm, store: store) { [other, dac] }

        let sameName = OutputDevice(id: 2, uid: "another", name: dac.name, transport: 0)
        let devices = [other, sameName, dac]
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        model.devices = devices
        for prompt in [nil, TerminalInput(read: { XCTFail("Already selected"); return nil }, write: { _ in })] {
            let plan = try TerminalPlan.resolve(options, store: store, prompt: prompt) { devices }
            try plan.configure(model)
            XCTAssertEqual(model.selectedUID, dac.uid)
            XCTAssertEqual(model.activeEarphone?.id, iem.id)
            XCTAssertEqual(model.settings.gainDB, -48)
        }
        var lines = ["", "", "1", "540", "y"].makeIterator()
        let quick = try TerminalQuick.prompt(TerminalInput(read: { lines.next() }, write: { _ in }),
                                             devices: devices, store: store)
        XCTAssertEqual(quick.uid, dac.uid)
        XCTAssertEqual(quick.profileID, iem.id)
        XCTAssertEqual(quick.gain, -48)
        try quick.configure(model)
        let override = try TerminalPlan.resolve(options + ["--device", other.name, "--gain", "-30"],
                                                store: store, prompt: nil) { [] }
        try override.configure(model)
        XCTAssertEqual(model.selectedUID, other.uid)
        XCTAssertEqual(model.settings.gainDB, -40)
        XCTAssertEqual(try store.loadUI()?.outputUID, dac.uid)
        XCTAssertEqual(try store.load().gainDB, -48)
        XCTAssertEqual(model.state, .idle)
        XCTAssertNil(model.sessionRecorder)
    }

    @MainActor func testRunRejectsAChangedDefaultBeforeApplyingItsPlan() throws {
        let devices = [dac, other]
        try store.saveUI(UIPreferences(outputUID: dac.uid))
        let saved = try TerminalPlan.resolve(options, store: store, prompt: nil) { devices }
        try store.saveUI(UIPreferences(outputUID: "offline"))
        let prompt = TerminalInput(read: {
            do { try self.store.saveUI(UIPreferences(outputUID: self.other.uid)) }
            catch { XCTFail(error.localizedDescription) }
            return "1"
        }, write: { _ in })
        let picked = try TerminalPlan.resolve(options, store: store, prompt: prompt) { devices }
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        model.devices = devices
        model.selectedUID = other.uid
        let settings = model.settings
        for stale in [saved, picked] {
            XCTAssertThrowsError(try stale.configure(model))
            XCTAssertEqual(model.selectedUID, other.uid)
            XCTAssertEqual(model.settings, settings)
            XCTAssertNil(model.sessionRecorder)
        }
        let explicit = try TerminalPlan.resolve(options + ["--device", dac.name], store: store) { devices }
        try explicit.configure(model)
        XCTAssertEqual(model.selectedUID, dac.uid)
        XCTAssertEqual(try store.loadUI()?.outputUID, other.uid)
    }

    @MainActor func testExplicitOutputCannotResolveToAnotherDeviceWithTheSameUID() throws {
        let alias = OutputDevice(id: 2, uid: dac.uid, name: "Another output", transport: 0)
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        model.devices = [other, alias, dac]
        model.selectedUID = other.uid
        let plan = try TerminalPlan(options + ["--device", dac.name])
        XCTAssertThrowsError(try plan.configure(model))
        XCTAssertEqual(model.selectedUID, other.uid)
        let quick = TerminalQuick(deviceID: dac.id, uid: dac.uid, name: dac.name, profileID: nil,
                                  gain: -45, program: .pink, music: nil, minutes: 10)
        XCTAssertThrowsError(try quick.configure(model))
        let input = TerminalInput(read: { "3" }, write: { _ in })
        XCTAssertThrowsError(try input.output(model.devices, savedUID: nil))
        model.selectedUID = alias.uid
        // Cancel any unexpected start before the asynchronous preparation task can run.
        defer { if model.canStop { model.stop() } }
        XCTAssertThrowsError(try model.controlBurnIn(.start(alias.name)))
        XCTAssertNil(model.sessionRecorder)
    }

    func testRedirectedPromptKeepsTheNextCommandWhenNoOutputIsSaved() throws {
        try XCTSkipIf(isatty(STDIN_FILENO) == 1, "Requires a noninteractive test runner.")
        XCTAssertThrowsError(try TerminalPlan.resolve(options, store: store) { [other] }) { error in
            XCTAssertTrue(error.localizedDescription.contains("--device"), error.localizedDescription)
        }
        try store.saveUI(UIPreferences(outputUID: dac.uid))
        let plan = try TerminalPlan.resolve(options, store: store) { [other, dac] }
        XCTAssertEqual(try plan.device(in: [other, dac]), dac)
    }

    func testNoImplicitSpeakerFallbackForScriptsAndNoAmbiguousUIDs() throws {
        XCTAssertThrowsError(try TerminalPlan.resolve(options, store: store, prompt: nil) { [other] })
        try store.saveUI(UIPreferences(outputUID: dac.uid))
        let replacement = OutputDevice(id: 3, uid: "replacement", name: dac.name, transport: 0)
        XCTAssertThrowsError(try TerminalPlan.resolve(options, store: store, prompt: nil) { [other, replacement] })
        let duplicate = OutputDevice(id: 4, uid: dac.uid, name: "Duplicate", transport: 0)
        XCTAssertThrowsError(try TerminalPlan.resolve(options, store: store, prompt: nil) { [dac, duplicate] })
        let plan = try TerminalPlan.resolve(options, store: store, prompt: nil) { [dac] }
        XCTAssertThrowsError(try plan.device(in: [dac, duplicate]))
        XCTAssertThrowsError(try plan.device(in: [other]))
        XCTAssertThrowsError(try TerminalInput().output([dac, duplicate], savedUID: dac.uid))
    }
}
