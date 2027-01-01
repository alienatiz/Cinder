import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp
@testable import CinderPlatform

final class TerminalQuickTests: XCTestCase {
    private let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    private let dac = OutputDevice(id: 0, uid: "test", name: "Test DAC", transport: 0)

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: store.directory.path) {
            try FileManager.default.removeItem(at: store.directory)
        }
    }

    private func prompt(_ lines: [String], output: @escaping (String) -> Void = { _ in }) throws -> TerminalQuick {
        var input = lines.makeIterator()
        return try TerminalQuick.prompt(TerminalInput(read: { input.next() }, write: output), devices: [dac], store: store)
    }

    func testDurationBoundariesAndNoImplicitStart() throws {
        for text in ["0", "1:60", "-2:00", "0:0", "1000:01", "60001", "1.1", "9223372036854775807:00",
                     "0h", "1:30h", "1001h", "9223372036854775807h", "-0:30", "-00:01"] {
            XCTAssertNil(TerminalQuick.duration(text))
        }
        XCTAssertEqual(TerminalQuick.duration("1000:00"), 60000)
        XCTAssertEqual(TerminalQuick.duration("0:01"), 1)
        XCTAssertEqual(TerminalQuick.duration("00:30"), 30)
        XCTAssertEqual(TerminalQuick.duration("7h"), 420)
        XCTAssertEqual(TerminalQuick.duration("1000H"), 60000)
        XCTAssertEqual(TerminalQuick.duration("600"), 600)
        for lines in [[], ["q"], ["1", "q"], ["1", "-45", "1", "9:00"], ["1", "-45", "1", "540", ""]] {
            XCTAssertThrowsError(try prompt(lines)) { XCTAssertTrue($0 is CancellationError) }
        }
        let pink = try prompt(["1", "-45", "1", "540", "y"])
        XCTAssertEqual(pink.program, .pink)
        XCTAssertNil(pink.music)
    }

    @MainActor func testHoursAndMinutesSurviveReviewAndTransferToTheApp() throws {
        var text = ""
        let plan = try prompt(["1", "-40", "5", "2", "7:60", "0:59", "7:30", "yes"]) { text += $0 }
        XCTAssertTrue(text.contains("Duration (H:MM)"))
        XCTAssertTrue(text.contains("Full cycle needs at least 1 hour"))
        XCTAssertTrue(text.contains("Review burn-in"))
        XCTAssertTrue(text.contains("Duration   7 h 30 min"))
        XCTAssertTrue(text.contains("Gain       -40 dB"))
        XCTAssertEqual(plan.minutes, 450)
        guard case .quick(let received) = try TerminalControl(plan.request) else { return XCTFail() }
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        model.devices = [dac]
        try received.configure(model)
        XCTAssertEqual(model.settings.hours, 7.5)
        XCTAssertEqual(model.settings.durationMinutes, 450)
        XCTAssertEqual(model.state, .idle)
        XCTAssertThrowsError(try prompt(["1", "-40", "5", "2", "7:30", "N"]))
    }

    func testReviewIdentifiesTheChosenOutputWhenDisplayNamesMatch() throws {
        let other = OutputDevice(id: 17, uid: "other", name: "Test\nDAC", transport: 0)
        var replies = ["2", "-44", "1", "7:30", "y"].makeIterator()
        var text = ""
        let input = TerminalInput(read: { replies.next() }, write: { text += $0 })
        let plan = try TerminalQuick.prompt(input, devices: [dac, other], store: store)
        let review = try XCTUnwrap(text.components(separatedBy: "Review burn-in\n").last)
        XCTAssertTrue(review.hasPrefix("  Output     #17  Test DAC  "))
        XCTAssertEqual(plan.uid, other.uid)
        XCTAssertEqual(plan.deviceID, other.id)
        XCTAssertEqual(plan.name, other.name)
    }

    @MainActor func testConfirmationKeepsDeviceAndPathOnSingleLinesWithoutChangingThePlan() throws {
        let device = OutputDevice(id: 0, uid: "usb", name: "USB\nDAC\u{1B}[2J", transport: 0)
        let path = "/Music/Mix\u{1B}[2J.flac"
        var replies = ["1", "-42", "4", "8", path, "15", "y"].makeIterator()
        var summary = ""
        let input = TerminalInput(read: { replies.next() }, write: { summary += $0 })
        let plan = try TerminalQuick.prompt(input, devices: [device], store: store)
        XCTAssertEqual(plan.name, device.name)
        XCTAssertEqual(plan.music, .track(path))
        XCTAssertFalse(summary.contains("\u{1B}"))
        XCTAssertFalse(summary.contains("USB\nDAC"))
        XCTAssertTrue(summary.contains("USB DAC"))
        XCTAssertTrue(summary.contains("  Output     USB DAC"))
        XCTAssertTrue(summary.contains("Mix"))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        model.devices = [device]
        model.selectedUID = device.uid
        let status = try model.controlBurnIn(.status)
        XCTAssertFalse(status.contains("\n"))
        XCTAssertFalse(status.contains("\u{1B}"))
    }

    @MainActor func testQuickSetupRequiresSafeGainAndAtLeastAnHourForFullCycle() throws {
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        try model.saveEarphone(id: nil, name: "Test", targetMinutes: 60, captureSetup: false, maximumGainDB: -46)
        model.historyWriter.flush()
        model.devices = [dac]
        var summary = ""
        let quick = try prompt(["1", "nan", "-29", "-44", "-48", "5", "2", "59", "9:00", "YES"]) { summary += $0 }
        XCTAssertTrue(summary.contains("Duration   9 h"))
        XCTAssertTrue(summary.contains("Balanced"))
        XCTAssertTrue(summary.contains("Test DAC"))
        try quick.configure(model)
        XCTAssertEqual(model.settings.hours, 9)
        XCTAssertEqual(model.settings.gainDB, -48)
        XCTAssertEqual(model.settings.selectedMusicPreset, .balanced)
        XCTAssertEqual(model.settings.selectedMusicSource, .preset)
        XCTAssertEqual(model.state, .idle)
        XCTAssertNil(model.sessionRecorder)
        XCTAssertNil(try store.loadUI())
        XCTAssertEqual(try store.load(), SessionSettings())
    }

    @MainActor func testQuicksetUsesTheIdleOwnersLiveOutputAndQuieterGain() throws {
        let old = OutputDevice(id: 1, uid: "previous", name: "Previous DAC", transport: 0)
        try store.saveUI(UIPreferences(outputUID: old.uid))
        try store.saveGainDefault(-32)
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        model.devices = [old, dac]
        model.selectedUID = dac.uid
        model.setGain(-54)
        let reply = try model.controlBurnIn(.quickReady)
        var lines = ["", "", "1", "15", "yes"].makeIterator()
        let input = TerminalInput(read: { lines.next() }, write: { _ in })
        let plan = try TerminalQuick.prompt(input, devices: model.devices, store: store, owner: reply)
        XCTAssertEqual(plan.uid, dac.uid)
        XCTAssertEqual(plan.gain, -54)
        XCTAssertEqual(try store.loadUI()?.outputUID, old.uid)
        XCTAssertEqual(try store.load().gainDB, -32)

        model.selectedUID = ""
        var choose = ["", "2", "-48", "2", "60", "yes"].makeIterator()
        let explicit = try TerminalQuick.prompt(TerminalInput(read: { choose.next() }, write: { _ in }),
                                                devices: model.devices, store: store,
                                                owner: model.controlBurnIn(.quickReady))
        XCTAssertEqual(explicit.uid, dac.uid)
        XCTAssertEqual(explicit.gain, -48)
        model.setGain(-5)
        var replies = ["2", "", "1", "1", "y"].makeIterator()
        let capped = try TerminalQuick.prompt(TerminalInput(read: { replies.next() }, write: { _ in }),
                                              devices: model.devices, store: store,
                                              owner: model.controlBurnIn(.quickReady))
        XCTAssertEqual(capped.gain, -30)
        var legacy = ["", "", "1", "10", "yes"].makeIterator()
        let saved = try TerminalQuick.prompt(TerminalInput(read: { legacy.next() }, write: { _ in }),
                                             devices: model.devices, store: store, owner: "ready")
        XCTAssertEqual(saved.uid, old.uid)
        XCTAssertEqual(saved.gain, -32)
        XCTAssertThrowsError(try TerminalQuick.prompt(input, devices: model.devices, store: store, owner: "invalid"))
    }

    @MainActor func testQuicksetUsesTheOwnersDeviceNumberForTheSameDAC() throws {
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        let local = OutputDevice(id: 97, uid: "usb", name: "Test DAC", transport: 0)
        let remote = OutputDevice(id: 99, uid: local.uid, name: local.name, transport: 0)
        let other = OutputDevice(id: 97, uid: "other", name: local.name, transport: 0)
        model.devices = [other, remote]
        model.selectedUID = remote.uid
        var lines = ["", "-60", "5", "2", "7:30", "yes"].makeIterator()
        let input = TerminalInput(read: { lines.next() }, write: { _ in })
        let plan = try TerminalQuick.prompt(input, devices: [local], store: store,
                                           owner: model.controlBurnIn(.quickReady), recheck: { [local] })
        guard case .quick(let received) = try TerminalControl(plan.request) else { return XCTFail() }
        XCTAssertEqual(received.deviceID, remote.id)
        let original = model.settings
        for stale in [[], [other], [local], [local, remote]] {
            model.devices = stale
            XCTAssertThrowsError(try received.configure(model))
            XCTAssertEqual(model.settings, original)
        }
        model.devices = [other, remote]
        try received.configure(model)
        XCTAssertEqual(model.device, remote)
        XCTAssertEqual(model.settings.durationMinutes, 450)
        XCTAssertEqual(model.settings.gainDB, -60)
        XCTAssertNil(model.sessionRecorder)
    }

    func testQuicksetRejectsChangesOnEitherSideOfThePrompt() throws {
        let local = TerminalOutput.snapshot(dac)
        let replacement = OutputDevice(id: 9, uid: dac.uid, name: dac.name, transport: 0)
        let remote = TerminalOutput.snapshot(replacement)
        func confirm(_ outputs: [TerminalOutput]?, current: [OutputDevice]) throws -> TerminalQuick {
            let defaults = TerminalQuick.Defaults(outputUID: dac.uid, gain: -60, profile: nil, outputs: outputs)
            let owner = String(decoding: try JSONEncoder().encode(defaults), as: UTF8.self)
            var lines = ["", "", "1", "7:30", "yes"].makeIterator()
            let input = TerminalInput(read: { lines.next() }, write: { _ in })
            return try TerminalQuick.prompt(input, devices: [dac], store: store, owner: owner, recheck: { current })
        }
        for stale in [[], [remote, local], [.init(id: remote.id, uid: dac.uid, name: "Renamed")],
                      [.init(id: remote.id, uid: "another", name: dac.name)]] {
            XCTAssertThrowsError(try confirm(stale, current: [dac]))
        }
        for stale in [[], [replacement], [dac, replacement]] {
            XCTAssertThrowsError(try confirm([remote], current: stale))
        }
        XCTAssertEqual(try confirm(nil, current: [dac]).deviceID, dac.id)
    }

    @MainActor func testQuicksetRejectsAnOutdatedAppSelectionBeforeApplyingThePlan() throws {
        let other = OutputDevice(id: 7, uid: "other", name: "Other DAC", transport: 0)
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        model.devices = [dac, other]
        model.selectedUID = dac.uid
        model.setGain(-38)
        let reply = try model.controlBurnIn(.quickReady)
        var answers = ["", "", "1", "7:30", "y"].makeIterator()
        let input = TerminalInput(read: { answers.next() }, write: { _ in })
        let plan = try TerminalQuick.prompt(input, devices: model.devices, store: store, owner: reply)
        guard case .quick(let received) = try TerminalControl(plan.request) else { return XCTFail() }

        model.setGain(-55)
        let quieter = model.settings
        XCTAssertThrowsError(try received.configure(model))
        XCTAssertEqual(model.settings, quieter)

        model.setGain(-38)
        model.selectedUID = other.uid
        XCTAssertThrowsError(try received.configure(model))
        XCTAssertEqual(model.selectedUID, other.uid)
        XCTAssertNil(model.sessionRecorder)

        var retry = ["1", "-52", "1", "7:30", "y"].makeIterator()
        let fresh = try TerminalQuick.prompt(TerminalInput(read: { retry.next() }, write: { _ in }),
                                             devices: model.devices, store: store,
                                             owner: model.controlBurnIn(.quickReady))
        try fresh.configure(model)
        XCTAssertEqual(model.selectedUID, dac.uid)
        XCTAssertEqual(model.settings.gainDB, -52)
    }

    @MainActor func testQuicksetRequiresReviewAfterEditingTheSameEarphones() throws {
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        model.devices = [dac]
        model.selectedUID = dac.uid
        try model.saveEarphone(id: nil, name: "First", targetMinutes: 60, captureSetup: false, maximumGainDB: -40)
        let id = try XCTUnwrap(model.activeEarphone?.id)
        model.setGain(-55)
        var answers = ["", "", "1", "15", "y"].makeIterator()
        let input = TerminalInput(read: { answers.next() }, write: { _ in })
        let plan = try TerminalQuick.prompt(input, devices: [dac], store: store, owner: model.controlBurnIn(.quickReady))
        try model.saveEarphone(id: id, name: "Second", targetMinutes: 60, captureSetup: false, maximumGainDB: -40)
        XCTAssertThrowsError(try plan.configure(model))
        try model.saveEarphone(id: id, name: "First", targetMinutes: 60, captureSetup: false, maximumGainDB: -45)
        XCTAssertEqual(model.settings.gainDB, -55)
        XCTAssertThrowsError(try plan.configure(model))
    }

    @MainActor func testStandaloneQuicksetRechecksSavedChoicesAfterThePrompt() throws {
        let other = OutputDevice(id: 7, uid: "other", name: "Second DAC", transport: 0)
        try store.saveUI(UIPreferences(outputUID: dac.uid))
        try store.saveGainDefault(-38)
        let plan = try prompt(["", "", "1", "7:30", "y"])
        try store.saveGainDefault(-55)
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        model.devices = [dac, other]
        model.selectedUID = dac.uid
        XCTAssertThrowsError(try plan.configure(model))
        XCTAssertEqual(model.settings.gainDB, -55)

        let retry = try prompt(["", "", "1", "7:30", "y"])
        try store.saveUI(UIPreferences(outputUID: other.uid))
        model.selectedUID = other.uid
        XCTAssertThrowsError(try retry.configure(model))
        XCTAssertEqual(model.selectedUID, other.uid)
        XCTAssertNil(model.sessionRecorder)

        let fresh = try prompt(["1", "-56", "1", "7:30", "y"])
        try fresh.configure(model)
        XCTAssertEqual(model.selectedUID, dac.uid)
        XCTAssertEqual(model.settings.gainDB, -56)
        XCTAssertEqual(try store.loadUI()?.outputUID, other.uid)
        XCTAssertEqual(try store.load().gainDB, -55)
    }

    @MainActor func testStandaloneQuicksetRejectsEditedProfileButAcceptsUnchangedGainCap() throws {
        var history = SessionHistory()
        var profile = EarphoneProfile(name: "Pair", targetMinutes: 60, settings: SessionSettings())
        profile.maximumGainDB = -48
        history.earphones = EarphoneLibrary()
        try history.earphones?.save(profile)
        let file = SessionHistoryStore(directory: store.directory)
        try file.save(history)
        let plan = try prompt(["1", "", "1", "15", "y"])
        profile.maximumGainDB = -40
        try history.earphones?.save(profile)
        try file.save(history)

        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        model.devices = [dac]
        XCTAssertThrowsError(try plan.configure(model))
        let fresh = try prompt(["1", "", "1", "15", "y"])
        try fresh.configure(model)
        XCTAssertEqual(model.settings.gainDB, -40)
        XCTAssertEqual(try store.load().gainDB, -30)
    }

    @MainActor func testIdleAppRunsConfirmedPlanOnceAndRestoresUnsavedChanges() throws {
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        model.devices = [dac]
        model.settings.hours = 3
        model.music = ["prior"]
        model.selectedMusic = ["prior"]
        let before = model.settings
        let quick = try prompt(["1", "-47", "4", "1", "20", "yes"])
        let request = try TerminalControl(quick.request)
        XCTAssertEqual(request, .quick(quick))
        XCTAssertNoThrow(try model.controlBurnIn(.quickReady))
        // Stay in the same main-actor turn and cancel before audio preparation gets a chance to run.
        XCTAssertTrue(try model.controlBurnIn(request).hasPrefix("preparing"))
        XCTAssertEqual(model.settings.gainDB, -47)
        XCTAssertEqual(model.settings.selectedMusicPreset, .classic)
        XCTAssertEqual(model.selectedUID, dac.uid)
        let id = try XCTUnwrap(model.sessionRecorder?.record.id)
        XCTAssertThrowsError(try model.controlBurnIn(.quickReady))
        XCTAssertThrowsError(try model.controlBurnIn(request))
        XCTAssertEqual(model.sessionRecorder?.record.id, id)
        model.stop()
        XCTAssertEqual(model.settings, before)
        XCTAssertEqual(model.selectedUID, "")
        XCTAssertEqual(model.playbackMusic, ["prior"])
        XCTAssertNil(model.quickSessionDefaults)
        XCTAssertEqual(model.sessionHistory.records.first?.id, id)
        XCTAssertEqual(model.sessionHistory.records.first?.settings.gainDB, -47)
    }

    @MainActor func testQuicksetDoesNotReselectADisconnectedPreviousOutput() throws {
        let prior = OutputDevice(id: 0, uid: "prior", name: "Other DAC", transport: 0)
        let replacement = OutputDevice(id: 98765432, uid: prior.uid, name: prior.name, transport: 0)
        for change in ["unchanged", "reconnected", "replaced", "unavailable", "ambiguous"] {
            let model = AppModel(storage: store, terminal: true)
            defer { model.shutdown() }
            model.devices = [prior, dac]
            model.selectedUID = prior.uid
            let quick = try prompt(["1", "-47", "1", "35", "yes"])
            try model.startQuickSession(quick)
            if change == "reconnected" || change == "unavailable" {
                model.updateDevices([dac])
            }
            if change == "ambiguous" {
                model.updateDevices([dac, prior, replacement])
            } else if change != "unavailable" {
                model.updateDevices([dac, change == "replaced" ? replacement : prior])
            }
            XCTAssertEqual(model.selectedUID, dac.uid)
            XCTAssertEqual(model.state, .preparing)
            let expected = change == "unchanged" ? prior.uid : ""
            model.persistUI()
            XCTAssertEqual(try store.loadUI()?.outputUID, expected, change)
            model.stop()
            XCTAssertEqual(model.selectedUID, expected, change)
            XCTAssertEqual(model.state, .idle)
        }
    }

    @MainActor func testOneOffRunDoesNotLeaveItsClockOnTheRestoredPlan() throws {
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        model.devices = [dac]
        model.selectedUID = dac.uid
        model.settings.program = .pink
        model.settings.hours = 0.25
        let quick = try prompt(["1", "-44", "2", "35", "yes"])
        for outcome in [SessionOutcome.completed, .stopped, .failed] {
            try model.startQuickSession(quick)
            let id = try XCTUnwrap(model.sessionRecorder?.record.id)
            model.state = .playing
            let elapsed = outcome == .completed ? 2_100.0 : 1_200.0
            model.snapshot.elapsed = elapsed
            model.snapshot.sound = elapsed
            model.updateSessionRecord(snapshot: model.snapshot, force: true)
            switch outcome {
            case .completed:
                model.state = .completed
                model.finishSessionRecord(.completed)
            case .failed:
                model.fail(CinderError.audio("Test failure"))
            default:
                model.state = .paused
                model.stop()
            }
            XCTAssertEqual(model.finishedSession?.id, id)
            XCTAssertEqual(model.finishedSession?.outcome, outcome)
            XCTAssertEqual(model.finishedSession?.settings.durationMinutes, 35)
            XCTAssertEqual(model.finishedSession?.elapsedSeconds, elapsed)
            XCTAssertEqual(model.snapshot, AudioSnapshot())
            let phase = outcome == .failed ? "failed" : "idle"
            XCTAssertTrue(try model.controlBurnIn(.status).hasPrefix("\(phase)  00:00:00 / 00:15:00"))
            model.error = nil
        }
    }

    @MainActor func testCompletedQuicksetKeepsHoursAndMinutesInHistory() throws {
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        model.devices = [dac]
        let previous = model.settings
        let plan = try prompt(["1", "-51", "5", "2", "7:30", "yes"])
        guard case .quick(let confirmed) = try TerminalControl(plan.request) else { return XCTFail() }
        try model.startQuickSession(confirmed)
        let id = try XCTUnwrap(model.sessionRecorder?.record.id)
        model.state = .playing
        model.snapshot.elapsed = model.sessionDurationSeconds
        model.snapshot.sound = PlaybackTiming.signalTime(elapsed: model.snapshot.elapsed, program: .fullCycle)
        model.updateSessionRecord(snapshot: model.snapshot, force: true)
        model.state = .completed
        model.sessionRecorder?.completeSession()
        model.planRun?.finishSession(at: Date())
        model.finishSessionRecord(.completed)
        XCTAssertEqual(model.settings, previous)
        model.historyWriter.flush()
        let records = try SessionHistoryStore(directory: store.directory).load().records
        XCTAssertEqual(records.map(\.id), [id])
        let record = try XCTUnwrap(records.first)
        XCTAssertEqual(record.outcome, .completed)
        XCTAssertEqual(record.settings.durationMinutes, 450)
        XCTAssertEqual(record.elapsedSeconds, 27_000)
        XCTAssertEqual(record.signalSeconds, 22_500)
        XCTAssertEqual(record.cycleRestSeconds, 4_500)
        for language in ["en", "ko", "ja"] {
            model.language = language
            XCTAssertTrue(model.sessionSummary(record).contains("07:30:00"))
        }
    }

    @MainActor func testCompletionAndFailureRestoreDefaultsAfterHistoryIsRecorded() throws {
        for completes in [true, false] {
            let model = AppModel(storage: store, terminal: true)
            defer { model.shutdown() }
            model.devices = [dac]
            let before = model.settings
            let plan = try prompt(["1", "-44", "1", "35", "y"])
            try model.startQuickSession(plan)
            if completes {
                model.state = .completed
                model.finishSessionRecord(.completed)
            } else {
                model.fail(CinderCore.CinderError.deviceChanged)
            }
            XCTAssertEqual(model.sessionHistory.records.first?.settings.durationMinutes, 35)
            XCTAssertEqual(model.settings, before)
            XCTAssertEqual(model.selectedUID, "")
            XCTAssertNil(model.quickSessionDefaults)
        }
    }

    @MainActor func testRefuseStaleDeviceProfileAndScheduleBeforeChangingSetup() throws {
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        let before = model.settings
        let quick = try prompt(["1", "-42", "1", "60", "y"])
        XCTAssertThrowsError(try TerminalControl(["quick-plan", "bad"]))
        XCTAssertThrowsError(try model.controlBurnIn(.quick(quick)))
        model.devices = [dac]
        model.armed = Date().addingTimeInterval(300)
        XCTAssertThrowsError(try model.controlBurnIn(.quick(quick)))
        XCTAssertNotNil(model.armed)
        model.cancelSchedule()
        try model.saveEarphone(id: nil, name: "Changed", targetMinutes: 60, captureSetup: false)
        XCTAssertThrowsError(try model.controlBurnIn(.quick(quick)))
        XCTAssertEqual(model.settings, before)
        XCTAssertNil(model.quickSessionDefaults)
        XCTAssertNil(model.sessionRecorder)
    }

    func testLibraryShowsFilenamesAndDistinguishesDuplicatesWithoutChangingPaths() throws {
        let folder = "/Users/example/Library/Mobile Documents/com~apple~CloudDocs/Audio/"
        let paths = ["Album A/Disc 1/Intro.flac", "Album B/Disc 1/Intro.flac", "Album B/02 - Starlight.flac"]
            .map { folder + $0 }
        try Documents.write(MusicPlaylist(paths: paths, selected: []),
                            to: store.directory.appendingPathComponent("swift-music-library-v1.json"))
        var text = ""
        let plan = try prompt(["1", "-40", "5", "9", "7:30", "y"]) { text += $0 }
        XCTAssertTrue(text.contains("8  Intro.flac  [Album A/Disc 1]"))
        XCTAssertTrue(text.contains("9  Intro.flac  [Album B/Disc 1]"))
        XCTAssertTrue(text.contains("10  02 - Starlight.flac\n"))
        XCTAssertTrue(text.contains("Music      Intro.flac  [Album B/Disc 1]"))
        XCTAssertFalse(text.contains("/Users/"))
        XCTAssertEqual(plan.music, .track(paths[1]))
    }

    @MainActor func testSelectOneLocalSongWithoutChangingSavedLibrary() throws {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/CinderApp/Resources/preset-balanced.flac").path
        let library = MusicPlaylist(paths: [path], selected: [])
        try Documents.write(library, to: store.directory.appendingPathComponent("swift-music-library-v1.json"))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        model.devices = [dac]
        let quick = try prompt(["1", "-45", "4", "8", "15", "yes"])
        XCTAssertEqual(quick.music, .track(path))
        let custom = try prompt(["1", "-45", "4", "9", path, "15", "yes"])
        XCTAssertEqual(quick, custom)
        try quick.configure(model)
        XCTAssertEqual(model.playbackMusic, [path])
        XCTAssertEqual(try store.savedPlaylist(), library)
        let bad = try prompt(["1", "-45", "4", "9", "/missing.wav", "15", "yes"])
        XCTAssertThrowsError(try bad.configure(model))
        model.state = .paused
        XCTAssertThrowsError(try quick.configure(model))
        XCTAssertEqual(model.state, .paused)
        XCTAssertEqual(model.playbackMusic, [path])
    }
}
