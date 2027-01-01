import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp
@testable import CinderPlatform

final class TerminalEarphoneTests: XCTestCase {
    private let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    private let dac = OutputDevice(id: 0, uid: "dac", name: "USB DAC", transport: 0)
    private var history: SessionHistoryStore { SessionHistoryStore(directory: store.directory) }

    override func tearDown() {
        try? FileManager.default.removeItem(at: store.directory)
        super.tearDown()
    }

    private func prepare(limit: Double = -40) throws -> EarphoneProfile {
        let preset = GainPreset(name: "Travel", gainDB: -12, outputUID: "other", outputName: "Portable DAC")
        try GainPresetStore(directory: store.directory).save(GainPresetLibrary().adding(preset))
        var target = EarphoneProfile(name: "My IEM", targetMinutes: 540, settings: SessionSettings())
        target.maximumGainDB = limit
        target.gainPresetID = preset.id
        var library = EarphoneLibrary()
        try library.save(target)
        try library.save(EarphoneProfile(name: "Other", targetMinutes: 90, settings: SessionSettings()))
        var saved = SessionHistory()
        saved.earphones = library
        try history.save(saved)
        try store.saveUI(UIPreferences(outputUID: dac.uid))
        try store.saveGainDefault(-55)
        return target
    }

    @MainActor func testExplicitConsentAndLimitsWithoutChangingResetGain() throws {
        let profile = try prepare()
        for answer in ["", "n", "q", nil] {
            var output = ""
            let input = TerminalInput(read: { answer }, write: { output += $0 })
            try CinderEntry.setIEM([profile.name], input: input, store: store) { [dac] }
            XCTAssertTrue(output.contains("Portable DAC"))
            XCTAssertTrue(output.contains("USB DAC"))
            XCTAssertTrue(output.contains("-40 dB"))
            XCTAssertEqual(try history.load().earphones?.selected, profile)
            XCTAssertEqual(try store.load().gainDB, -55)
        }
        var lines = ["1", "yes"].makeIterator()
        try CinderEntry.setIEM([], input: TerminalInput(read: { lines.next() }, write: { _ in }), store: store) { [dac] }
        XCTAssertEqual(try store.load().gainDB, -40)
        XCTAssertEqual(try store.load().resetGainDB, -55)
        XCTAssertEqual(try store.loadUI()?.outputUID, dac.uid)
    }

    @MainActor func testOutputPresetFollowsConfirmedGainAcrossProfilesOnOneDAC() throws {
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        model.devices = [dac]
        model.selectedUID = dac.uid
        model.setGain(-40)
        try model.saveEarphone(id: nil, name: "A", targetMinutes: 60, captureSetup: true, gain: .saveCurrent(name: "First"))
        let first = try XCTUnwrap(model.activeEarphone)
        let original = try XCTUnwrap(model.linkedGainPreset)
        model.setGain(-52)
        try model.saveEarphone(id: nil, name: "B", targetMinutes: 60, captureSetup: true, gain: .saveCurrent(name: "Second"))
        let second = try XCTUnwrap(model.activeEarphone)

        let offer = try XCTUnwrap(model.selectEarphone(first.id))
        XCTAssertNil(model.selectedGainPreset)
        XCTAssertEqual(model.settings.gainDB, -52)
        model.confirmGainPreset(offer)
        XCTAssertEqual(model.selectedGainPreset, original)

        let reply = try model.controlBurnIn(.earphones(.select(second.id, second.name)))
        let review = try JSONDecoder().decode(TerminalEarphones.Review.self, from: Data(reply.utf8))
        XCTAssertNil(model.selectedGainPreset)
        XCTAssertEqual(model.settings.gainDB, -40)
        _ = try model.controlBurnIn(.earphones(.apply(review)))
        XCTAssertEqual(model.settings.gainDB, -52)
        let selected = try XCTUnwrap(model.selectedGainPreset)
        XCTAssertEqual(selected.id, second.gainPresetID)
        model.setGain(-55)
        XCTAssertTrue(model.saveGainPreset(name: selected.name, replacing: selected.id))
        XCTAssertEqual(model.linkedGainPreset?.gainDB, -55)
        XCTAssertEqual(try GainPresetStore(directory: store.directory).load().presets.first, original)
    }

    @MainActor func testStaleAndMissingOutputsCannotApplyGain() throws {
        XCTAssertThrowsError(try CinderEntry.setIEM([], store: store))
        let profile = try prepare()
        XCTAssertThrowsError(try CinderEntry.setIEM(["missing"], store: store))
        XCTAssertThrowsError(try CinderEntry.setIEM([], input: TerminalInput(read: { "q" }, write: { _ in }), store: store))
        XCTAssertEqual(try history.load().earphones?.selected?.name, "Other")
        let input = TerminalInput(read: { XCTFail("No output to confirm"); return "yes" }, write: { _ in })
        try CinderEntry.setIEM([profile.name], input: input, store: store) { [] }
        var connected = true
        let confirm = TerminalInput(read: { connected = false; return "yes" }, write: { _ in })
        XCTAssertThrowsError(try CinderEntry.setIEM([profile.name], input: confirm, store: store) { connected ? [dac] : [] })
        XCTAssertEqual(try store.load().gainDB, -55)
    }

    func testProfileSelectionStillExchangesRequestsWithTheFirstBeta() throws {
        enum Legacy: Codable, Equatable { case select(UUID, String) }
        let profile = try prepare()
        let legacy = Legacy.select(profile.id, profile.name)
        let original = try JSONEncoder().encode(legacy)
        XCTAssertEqual(try JSONDecoder().decode(TerminalEarphones.self, from: original), .select(profile.id, profile.name))

        let previous = try history.load().earphones?.selectedID
        let choice = TerminalEarphones.Choice(profile, selectedID: previous)
        let updated = TerminalEarphones.select(profile.id, profile.name, reviewed: choice, previousID: previous)
        XCTAssertEqual(try JSONDecoder().decode(Legacy.self, from: JSONEncoder().encode(updated)), legacy)
    }

    @MainActor func testSetIEMKeepsANewerAppSelectionWhenTheTargetWasNotSelected() throws {
        let target = try prepare()
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        try model.saveEarphone(id: nil, name: "Third", targetMinutes: 90, captureSetup: false)
        let third = try XCTUnwrap(model.activeEarphone?.id)
        let other = try XCTUnwrap(model.earphones.profiles.first { $0.name == "Other" })
        model.selectEarphone(other.id)
        try model.listenForTerminalCommands()
        let input = TerminalInput(read: {
            model.selectEarphone(third)
            model.historyWriter.flush()
            return "1"
        }, write: { _ in })
        XCTAssertThrowsError(try CinderEntry.setIEM([], input: input, store: store) { [dac] })
        XCTAssertEqual(model.activeEarphone?.id, third)
        XCTAssertEqual(try history.load().earphones?.selectedID, third)
        XCTAssertEqual(model.settings.gainDB, -55)

        let decline = TerminalInput(read: { "n" }, write: { _ in })
        try CinderEntry.setIEM([target.name], input: decline, store: store) { [dac] }
        XCTAssertEqual(model.activeEarphone?.id, target.id)
        XCTAssertEqual(model.settings.gainDB, -55)
    }

    @MainActor func testSetIEMRequiresReviewAfterTheDisplayedLimitChanges() throws {
        let target = try prepare()
        let input = TerminalInput(read: {
            do {
                var saved = try self.history.load()
                let selected = saved.earphones?.selectedID
                var edited = target
                edited.maximumGainDB = -58
                try saved.earphones?.save(edited)
                saved.earphones?.selectedID = selected
                try self.history.save(saved)
            } catch { XCTFail(error.localizedDescription) }
            return "1"
        }, write: { _ in })
        XCTAssertThrowsError(try CinderEntry.setIEM([], input: input, store: store) { [dac] })
        XCTAssertEqual(try history.load().earphones?.selected?.name, "Other")
        XCTAssertEqual(try history.load().earphones?.profiles.first?.id, target.id)
        XCTAssertEqual(try store.load().gainDB, -55)
    }

    @MainActor func testRunningOwnerRejectsStaleConsentAndBusyChanges() throws {
        let profile = try prepare(limit: -5)
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        model.devices = [dac]
        model.selectedUID = dac.uid
        let command = try TerminalControl(TerminalEarphones.select(profile.id, profile.name).request)
        model.state = .playing
        XCTAssertThrowsError(try model.controlBurnIn(command))
        XCTAssertEqual(model.activeEarphone?.name, "Other")
        model.state = .idle
        let reply = try model.controlBurnIn(command)
        XCTAssertEqual(try history.load().earphones?.selected, profile)
        let review = try JSONDecoder().decode(TerminalEarphones.Review.self, from: Data(reply.utf8))
        let apply = try TerminalControl(TerminalEarphones.apply(review).request)
        model.state = .paused
        XCTAssertThrowsError(try model.controlBurnIn(apply))
        XCTAssertEqual(model.state, .paused)
        model.state = .idle
        model.settings.gainDB = -54
        XCTAssertThrowsError(try model.controlBurnIn(apply))
        model.settings.gainDB = -55
        let presets = model.gainPresetLibrary
        model.gainPresetLibrary.presets[0].gainDB = -50
        XCTAssertThrowsError(try model.controlBurnIn(apply))
        model.gainPresetLibrary = presets
        XCTAssertEqual(try model.controlBurnIn(apply), "-30 dB")
        XCTAssertEqual(model.settings.gainDB, -30)
        XCTAssertEqual(try store.load().gainDB, -30)
        XCTAssertThrowsError(try model.controlBurnIn(apply))
    }
}
