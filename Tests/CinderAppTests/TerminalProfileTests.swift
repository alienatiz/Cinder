import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp
@testable import CinderPlatform

final class TerminalProfileTests: XCTestCase {
    private let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    private var history: SessionHistoryStore { SessionHistoryStore(directory: store.directory) }

    override func tearDown() {
        try? FileManager.default.removeItem(at: store.directory)
        super.tearDown()
    }

    @MainActor @discardableResult
    private func manage(_ args: [String], _ replies: [String] = []) throws -> String {
        var lines = replies.makeIterator()
        var text = ""
        let input = TerminalInput(read: { lines.next() }, write: { text += $0 })
        try CinderEntry.manageIEM(args, input: input, store: store) { [] }
        return text
    }

    @MainActor func testFirstProfileWithNoAppOrDAC() throws {
        XCTAssertTrue(try manage([]).contains("iem add"))
        try manage(["add"], ["  My B90 ", "9:00", "-42"])
        let saved = try XCTUnwrap(history.load().earphones?.selected)
        XCTAssertEqual(saved.name, "My B90")
        XCTAssertEqual(saved.targetMinutes, 540)
        XCTAssertEqual(saved.maximumGainDB, -42)
        XCTAssertEqual(saved.setup, EarphoneSetup(try store.load()))
        XCTAssertNil(try store.loadUI())
        XCTAssertTrue(try manage(["list"]).contains("* My B90  00:00:00 / 09:00:00"))
        try manage(["add", "두 번째"], ["", ""])
        let next = try XCTUnwrap(history.load().earphones?.selected)
        XCTAssertEqual(next.targetMinutes, PlaybackPlan.targetMinutes)
        XCTAssertNil(next.maximumGainDB)
        XCTAssertEqual(try history.load().earphones?.profiles.count, 2)
    }

    @MainActor func testPendingAddPreservesANewerProfileSelection() throws {
        for name in ["First", "Second"] {
            var firstPrompt = true
            let input = TerminalInput(read: {
                if firstPrompt {
                    firstPrompt = false
                    do { try self.manage(["add", name], ["", "-55"]) }
                    catch { XCTFail(error.localizedDescription) }
                }
                return ""
            }, write: { _ in })
            XCTAssertThrowsError(try CinderEntry.manageIEM(["add", "Pending"], input: input, store: store) { [] })
            let library = try XCTUnwrap(history.load().earphones)
            XCTAssertEqual(library.selected?.name, name)
            XCTAssertEqual(library.selected?.maximumGainDB, -55)
            XCTAssertFalse(library.profiles.contains { $0.name == "Pending" })
        }
        try manage(["add", "Pending"], ["", ""])
        XCTAssertEqual(try history.load().earphones?.selected?.name, "Pending")
    }

    func testAddRequestsRemainCompatibleWithTheFirstBeta() throws {
        enum Legacy: Codable, Equatable { case add(TerminalEarphones.Fields) }
        let fields = TerminalEarphones.Fields(name: "New", minutes: 90, limit: -45)
        let legacy = Legacy.add(fields)
        let decoded = try JSONDecoder().decode(TerminalEarphones.self, from: JSONEncoder().encode(legacy))
        XCTAssertEqual(decoded, .add(fields))
        let checked = TerminalEarphones.add(fields, selection: .init(profile: nil))
        let data = try JSONEncoder().encode(checked)
        XCTAssertEqual(try JSONDecoder().decode(Legacy.self, from: data), legacy)
        XCTAssertEqual(try JSONDecoder().decode(TerminalEarphones.self, from: data), checked)
    }

    @MainActor func testAddRejectsAnEditedGainLimitInTheRunningApp() throws {
        try manage(["add", "Active"], ["", "-38"])
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        let active = try XCTUnwrap(model.activeEarphone)
        let choice = TerminalEarphones.Choice(active, selectedID: active.id)
        let fields = TerminalEarphones.Fields(name: "New", minutes: 90, limit: nil)
        let request = TerminalEarphones.add(fields, selection: .init(profile: choice))
        let command = try TerminalControl(request.request)
        try model.changeEarphones(waitForSave: true) { library in
            var updated = active
            updated.maximumGainDB = -55
            try library.save(updated)
        }
        XCTAssertThrowsError(try model.controlBurnIn(command))
        XCTAssertEqual(model.activeEarphone?.id, active.id)
        XCTAssertEqual(model.settings.gainDB, -55)
        XCTAssertEqual(try history.load().earphones, model.earphones)
    }

    @MainActor func testRejectedAndCancelledAddsDoNotWrite() throws {
        try manage(["add", "B90"], ["", "-50"])
        let before = try history.load()
        XCTAssertThrowsError(try manage(["add", "b90"], ["", ""]))
        XCTAssertThrowsError(try manage(["add", "Bad\nName"]))
        for replies in [["0"], ["1:60"], ["60001"], ["", "nan"], ["", "5"], ["", "q"], [""]] {
            XCTAssertThrowsError(try manage(["add", "New"], replies))
        }
        XCTAssertThrowsError(try manage(["list", "B90"]))
        XCTAssertThrowsError(try manage(["unknown"]))
        XCTAssertEqual(try history.load(), before)
    }

    @MainActor func testEditingKeepsTotalsChecksPresetSetupAndSelection() throws {
        try manage(["add", "B90"], ["90", "-44"])
        var saved = try history.load()
        var original = try XCTUnwrap(saved.earphones?.selected)
        original.lastCheck = EarphoneCheckResult(verdict: .clear, note: "Left and right")
        original.gainPresetID = UUID().uuidString
        try saved.earphones?.save(original)
        var run = SessionRecord(startedAt: Date(), outputName: "DAC", settings: SessionSettings(), earphone: original)
        run.signalSeconds = 45
        run.elapsedSeconds = 60
        saved.upsert(run)
        _ = saved.recoverInterrupted()
        try history.save(saved)
        try manage(["add", "Other"], ["", ""])
        let before = try history.load()
        try manage(["edit"], ["1", "B90 Blue", "9:05", ""])
        let after = try history.load()
        var expected = try XCTUnwrap(before.earphones?.profiles.first)
        expected.name = "B90 Blue"
        expected.targetMinutes = 545
        XCTAssertEqual(after.earphones?.profiles.first, expected)
        XCTAssertEqual(after.records, before.records)
        XCTAssertEqual(after.earphones?.selected?.name, "Other")
        try manage(["edit", "B90 Blue"], ["", "", "none"])
        XCTAssertNil(try history.load().earphones?.profiles.first?.maximumGainDB)
    }

    @MainActor func testStaleEditAndDuplicateRenameAreRejected() throws {
        try manage(["add", "B90"], ["", ""])
        let choice = TerminalEarphones.Choice(try XCTUnwrap(history.load().earphones?.selected), selectedID: nil)
        try manage(["add", "Other"], ["", ""])
        try manage(["edit", "B90"], ["", "30", "-45"])
        let before = try history.load()
        let change = TerminalEarphones.edit(choice, .init(name: "Old", minutes: 30, limit: nil))
        XCTAssertThrowsError(try change.perform(store: store))
        XCTAssertThrowsError(try manage(["edit", "B90"], ["other", "", ""]))
        XCTAssertThrowsError(try manage(["edit", "Missing"]))
        XCTAssertThrowsError(try manage(["edit", "Other"], ["", "", "q"]))
        XCTAssertEqual(try history.load(), before)
    }

    @MainActor func testDeleteRequiresConsentAndRetainsRecordsAndPresets() throws {
        try manage(["add", "A"], ["", ""])
        try manage(["add", "B"], ["", ""])
        let presets = GainPresetStore(directory: store.directory)
        let gain = GainPreset(name: "Travel", gainDB: -46)
        try presets.save(GainPresetLibrary().adding(gain))
        var saved = try history.load()
        var profile = try XCTUnwrap(saved.earphones?.selected)
        profile.gainPresetID = gain.id
        try saved.earphones?.save(profile)
        saved.upsert(SessionRecord(startedAt: Date(), outputName: "DAC", settings: SessionSettings(), earphone: profile))
        _ = saved.recoverInterrupted()
        try history.save(saved)
        let before = try history.load()
        for replies in [[], [""], ["n"], ["q"], ["maybe"]] {
            XCTAssertThrowsError(try manage(["delete", "B"], replies))
            XCTAssertEqual(try history.load(), before)
        }
        try manage(["delete"], ["1", "y"])
        XCTAssertEqual(try history.load().earphones?.selected?.id, profile.id)
        try manage(["delete", "B"], ["yes"])
        let after = try history.load()
        XCTAssertNil(after.earphones?.selectedID)
        XCTAssertEqual(after.earphones?.profiles, [])
        XCTAssertEqual(after.records, before.records)
        XCTAssertEqual(try presets.load().presets, [gain])
    }

    @MainActor func testOwnerRejectsStaleDeleteAndPlaybackDuringConfirmation() throws {
        try manage(["add", "B90"], ["", ""])
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        let profile = try XCTUnwrap(model.activeEarphone)
        let request = TerminalEarphones.delete(.init(profile, selectedID: profile.id))
        let command = try TerminalControl(request.request)
        model.state = .playing
        XCTAssertThrowsError(try model.controlBurnIn(command))
        XCTAssertEqual(model.state, .playing)
        model.state = .idle
        try model.saveEarphone(id: profile.id, name: "Renamed", targetMinutes: 90, captureSetup: false)
        XCTAssertThrowsError(try model.controlBurnIn(command))
        XCTAssertEqual(model.activeEarphone?.name, "Renamed")
    }

    @MainActor func testLinkAndUnlinkDoNotApplyGainOrSelectAnotherProfile() throws {
        let presets = GainPresetStore(directory: store.directory)
        let preset = GainPreset(name: "Portable", gainDB: -10, outputUID: "other", outputName: "Travel DAC")
        try presets.save(GainPresetLibrary().adding(preset))
        try store.saveGainDefault(-54)
        try manage(["add", "B90"], ["", "-45"])
        try manage(["add", "Other"], ["", ""])
        let result = try manage(["gain"], ["1", "1"])
        XCTAssertTrue(result.contains("Portable"))
        XCTAssertTrue(result.contains("Travel DAC"))
        let linked = try history.load().earphones
        XCTAssertEqual(linked?.profiles.first?.gainPresetID, preset.id)
        XCTAssertEqual(linked?.selected?.name, "Other")
        XCTAssertThrowsError(try manage(["gain", "B90"], ["q"]))
        XCTAssertEqual(try history.load().earphones, linked)
        try manage(["gain", "B90"], ["2"])
        XCTAssertNil(try history.load().earphones?.profiles.first?.gainPresetID)
        XCTAssertEqual(try presets.load().presets, [preset])
        XCTAssertEqual(try store.load().gainDB, -54)
    }

    @MainActor func testMissingSharedPresetStaysVisibleForRepairWithoutRelinkingByName() throws {
        let presets = GainPresetStore(directory: store.directory)
        let original = GainPreset(name: "USB", gainDB: -45)
        try presets.save(GainPresetLibrary().adding(original))
        for name in ["B90", "B80"] {
            try manage(["add", name], ["", ""])
            try manage(["gain", name], ["1"])
        }
        let shared = try manage(["list"]).split(separator: "\n")
        XCTAssertEqual(shared.filter { $0.hasSuffix("[preset]") }.count, 2)
        let before = try history.load()
        let replacement = GainPreset(name: "USB", gainDB: -54)
        try presets.save(GainPresetLibrary().adding(replacement))
        let listed = try manage(["list"]).split(separator: "\n")
        XCTAssertEqual(listed.filter { $0.hasSuffix("[preset unavailable]") }.count, 2)
        XCTAssertEqual(try history.load(), before)
        try manage(["gain", "B90"], ["2"])
        XCTAssertEqual(try history.load().earphones?.profiles.map(\.gainPresetID), [nil, original.id])
        try manage(["gain", "B80"], ["1"])
        XCTAssertEqual(try history.load().earphones?.profiles.map(\.gainPresetID), [nil, replacement.id])
        XCTAssertFalse(try manage(["list"]).contains("unavailable"))
        XCTAssertEqual(try presets.load().presets, [replacement])
    }

    @MainActor func testOwnerRejectsChangedPresetAndBusyLink() throws {
        try manage(["add", "B90"], ["", ""])
        let preset = GainPreset(name: "Studio", gainDB: -45)
        let presets = GainPresetStore(directory: store.directory)
        try presets.save(GainPresetLibrary().adding(preset))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        let profile = try XCTUnwrap(model.activeEarphone)
        let request = TerminalEarphones.link(.init(profile, selectedID: profile.id), preset)
        let command = try TerminalControl(request.request)
        model.state = .paused
        XCTAssertThrowsError(try model.controlBurnIn(command))
        model.state = .idle
        model.gainPresetLibrary.presets[0].gainDB = -30
        XCTAssertThrowsError(try model.controlBurnIn(command))
        XCTAssertNil(model.linkedGainPreset)
        model.gainPresetLibrary.presets[0] = preset
        _ = try model.controlBurnIn(command)
        XCTAssertEqual(try history.load().earphones?.selected?.gainPresetID, preset.id)
        XCTAssertEqual(model.linkedGainPreset, preset)
        XCTAssertEqual(model.settings.gainDB, GainPolicy.initial)
    }

    @MainActor func testCreateFromEmptyLibraryThenApplyOnlyWithConsent() throws {
        let dac = OutputDevice(id: 1, uid: "usb", name: "Fake DAC", transport: 0)
        try store.saveUI(UIPreferences(outputUID: dac.uid))
        try store.saveGainDefault(-32)
        try manage(["add", "IEM"], ["", "-45"])
        let file = GainPresetStore(directory: store.directory)
        func create(_ answers: [String]) throws {
            var lines = answers.makeIterator()
            let input = TerminalInput(read: { lines.next() }, write: { _ in })
            try CinderEntry.manageIEM(["gain", "IEM"], input: input, store: store) { [dac] }
        }
        XCTAssertThrowsError(try manage(["gain", "IEM"], ["1"]))
        XCTAssertThrowsError(try create(["1", "", "-35"]))
        XCTAssertThrowsError(try create(["1", "", "q"]))
        XCTAssertTrue(try file.load().presets.isEmpty)
        try create(["1", "", ""])
        let first = try XCTUnwrap(file.load().presets.first)
        XCTAssertEqual(first.name, "IEM")
        XCTAssertEqual(first.gainDB, -45)
        XCTAssertEqual(first.outputUID, dac.uid)
        XCTAssertEqual(try history.load().earphones?.selected?.gainPresetID, first.id)
        XCTAssertThrowsError(try create(["3", "iem", "-49"]))
        try create(["3", "", "-49"])
        let saved = try file.load().presets
        XCTAssertEqual(saved.count, 2)
        XCTAssertEqual(saved.first, first)
        XCTAssertEqual(saved.last?.name, "IEM (2)")
        XCTAssertEqual(try history.load().earphones?.selected?.gainPresetID, saved.last?.id)
        XCTAssertEqual(try store.load().gainDB, -32)
        let consent = TerminalInput(read: { "yes" }, write: { _ in })
        try CinderEntry.setIEM(["IEM"], input: consent, store: store) { [dac] }
        XCTAssertEqual(try store.load().gainDB, -49)
        XCTAssertEqual(try store.load().resetGainDB, -32)
    }

    @MainActor func testOwnerRechecksOutputGainAndProfileLimitBeforeCreatingPreset() throws {
        try manage(["add", "B90"], ["", "-45"])
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        let dac = OutputDevice(id: 2, uid: "usb", name: "Fake DAC", transport: 0)
        model.devices = [dac]
        model.selectedUID = dac.uid
        let profile = try XCTUnwrap(model.activeEarphone)
        let choice = TerminalEarphones.Choice(profile, selectedID: profile.id)
        let output = TerminalOutput(id: dac.id, uid: dac.uid, name: dac.name)
        let reviewed = TerminalEarphones.GainSource(output: output, current: model.settings.gainDB)
        let request = TerminalEarphones.create(choice, reviewed, "Test", -50)
        let command = try TerminalControl(request.request)
        XCTAssertThrowsError(try model.controlBurnIn(.earphones(.create(choice, reviewed, "Test", -35))))
        model.devices = []
        XCTAssertThrowsError(try model.controlBurnIn(command))
        model.devices = [dac]
        model.settings.gainDB = -55
        XCTAssertThrowsError(try model.controlBurnIn(command))
        XCTAssertTrue(model.gainPresetLibrary.presets.isEmpty)
        model.settings.gainDB = reviewed.current
        _ = try model.controlBurnIn(command)
        XCTAssertEqual(model.linkedGainPreset?.gainDB, -50)
        XCTAssertEqual(model.settings.gainDB, reviewed.current)
        XCTAssertEqual(try GainPresetStore(directory: store.directory).load(), model.gainPresetLibrary)
    }

    @MainActor func testOwnerPersistsOnlyWhenIdle() throws {
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        let request = TerminalEarphones.add(.init(name: "B90", minutes: 540, limit: -48))
        let command = try TerminalControl(request.request)
        for state in [PlaybackState.playing, .paused, .preparing] {
            model.state = state
            XCTAssertThrowsError(try model.controlBurnIn(command))
            XCTAssertEqual(model.state, state)
            XCTAssertNil(try history.load().earphones)
        }
        model.state = .idle
        _ = try model.controlBurnIn(command)
        XCTAssertEqual(try history.load().earphones?.selected?.name, "B90")
        XCTAssertEqual(model.settings.gainDB, -48)
        XCTAssertEqual(model.state, .idle)
    }
}
