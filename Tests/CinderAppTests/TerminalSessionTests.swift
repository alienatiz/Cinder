import XCTest
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class TerminalSessionTests: XCTestCase {
    private let options = ["--device", "USB DAC", "--minutes", "540"]

    func testSessionOwnershipIsExclusiveAndReleasedWhenOwnerExits() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let first = try SessionOwner(directory: dir)
            defer { withExtendedLifetime(first) {} }
            XCTAssertThrowsError(try SessionOwner(directory: dir))
        }
        XCTAssertNoThrow(try SessionOwner(directory: dir))
    }

    @MainActor func testWindowReplyProtectsForegroundRunBeforeTheGUIOpens() throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        let handoff = TerminalHandoff()
        model.presentWindow = handoff.request
        XCTAssertTrue(handoff.shouldStop(on: SIGHUP))
        for destination in [TerminalWindow.main, .compact, .output] {
            XCTAssertEqual(try model.controlBurnIn(.window(destination)), destination.rawValue)
            XCTAssertEqual(handoff.window, destination)
            XCTAssertFalse(handoff.shouldStop(on: SIGHUP))
            XCTAssertTrue(handoff.shouldStop(on: SIGINT))
            XCTAssertTrue(handoff.shouldStop(on: SIGTERM))
        }
        _ = try model.controlBurnIn(.window(.hide))
        XCTAssertTrue(handoff.shouldStop(on: SIGHUP))
        XCTAssertTrue(TerminalHandoff().shouldStop(on: SIGHUP))
    }

    @MainActor func testAttachingWindowsKeepsTheForegroundSessionAndControls() throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.devices = [OutputDevice(id: 0, uid: "demo", name: "USB DAC", transport: 0)]
        try TerminalPlan(options + ["--gain", "-48"]).configure(model)
        try model.listenForTerminalCommands()
        let port = try XCTUnwrap(model.terminalPort)
        model.state = .playing
        model.snapshot.elapsed = 321
        model.beginSessionRecord()
        let id = try XCTUnwrap(model.sessionRecorder?.record.id)
        let gui = InterfaceLaunch(window: .output, session: model).model()
        try gui.listenForTerminalCommands()
        XCTAssertTrue(gui === model)
        XCTAssertTrue(gui.terminalPort === port)
        XCTAssertEqual(gui.tab, 2)
        XCTAssertEqual(gui.state, .playing)
        XCTAssertEqual(gui.snapshot.elapsed, 321)
        XCTAssertEqual(gui.selectedUID, "demo")
        XCTAssertEqual(gui.settings.gainDB, -48)
        XCTAssertEqual(gui.sessionRecorder?.record.id, id)
        gui.togglePause()
        XCTAssertEqual(model.state, .pausing)
        model.state = .paused
        let compact = InterfaceLaunch(window: .compact, session: model).model()
        XCTAssertEqual(CompactClock(model: compact, now: Date()).seconds, 32400 - 321)
        compact.stop()
        XCTAssertEqual(model.state, .idle)
        XCTAssertEqual(model.sessionHistory.records.map(\.id), [id])
        XCTAssertNil(try store.loadUI())
    }

    @MainActor func testTerminalStopDuringSplitRestSavesOneRecordAfterWindowChanges() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: directory), terminal: true)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: directory) }
        model.devices = [OutputDevice(id: 0, uid: "demo", name: "USB DAC", transport: 0)]
        model.selectedUID = "demo"
        model.outputRate = 384_000
        model.settings.gainDB = -48
        model.settings.program = .fullCycle
        let plan = PlaybackPlan(mode: .split40, sessionMinutes: 60, restMinutes: 30)
        model.settings.playbackPlan = plan
        model.planRun = try PlaybackPlanRun(plan: plan, customMinutes: 60, program: .fullCycle)
        model.state = .playing
        model.beginSessionRecord()
        let id = try XCTUnwrap(model.sessionRecorder?.record.id)
        let main = InterfaceLaunch(window: .quick, session: model).model()
        main.snapshot.elapsed = 3600
        main.snapshot.sound = 3000
        main.updateSessionRecord(snapshot: main.snapshot, force: true)
        main.state = .completed
        main.sessionRecorder?.completeSession()
        main.planRun?.finishSession(at: Date())
        main.armed = main.planRun?.nextStart
        main.snapshot = AudioSnapshot()
        main.updateSessionRecord(snapshot: main.snapshot, force: true)

        let compact = InterfaceLaunch(window: .compact, session: main).model()
        XCTAssertEqual(try compact.controlBurnIn(.status), "resting")
        XCTAssertThrowsError(try compact.controlBurnIn(.resume))
        XCTAssertTrue(try compact.controlBurnIn(.stop).hasPrefix("idle"))
        XCTAssertThrowsError(try main.controlBurnIn(.stop))
        XCTAssertNil(model.armed)
        XCTAssertEqual(model.planRun?.phase, .cancelled)
        XCTAssertEqual(model.selectedUID, "demo")
        XCTAssertEqual(model.outputRate, 384_000)
        XCTAssertEqual(model.settings.gainDB, -48)
        model.historyWriter.flush()
        let records = try SessionHistoryStore(directory: directory).load().records
        XCTAssertEqual(records.map(\.id), [id])
        XCTAssertEqual(records.first?.outcome, .stopped)
        XCTAssertEqual(records.first?.elapsedSeconds, 3600)
        XCTAssertEqual(records.first?.signalSeconds, 3000)
    }

    func testParseAndRejectUnsafeOrAmbiguousPlans() throws {
        let plan = try TerminalPlan(options + ["--signal", "fullCycle", "--gain", "-48"])
        XCTAssertEqual(plan.program, .fullCycle)
        XCTAssertEqual(plan.hours, 9)
        XCTAssertEqual(plan.gain, -48)
        XCTAssertEqual(try TerminalPlan(options).program, .pink)
        for invalid in [[], ["--device", "USB DAC"], ["--minutes", "3"], options + ["--signal", "other"],
                        options + ["--minutes", "10"], options + ["--gain"], options + ["--gain", "nan"],
                        options + ["--gain", "-29"], options + ["--gain", "-61"],
                        ["--device", "A", "--minutes", "59", "--signal", "fullCycle"],
                        ["--device", "A", "--minutes", "60001"]] {
            XCTAssertThrowsError(try TerminalPlan(invalid))
        }
        let output = OutputDevice(id: 0, uid: "a", name: "USB DAC", transport: 0)
        XCTAssertThrowsError(try plan.device(in: []))
        XCTAssertThrowsError(try plan.device(in: [output, output]))
        XCTAssertEqual(try plan.device(in: [output]), output)
    }

    @MainActor func testTerminalSetupPreservesPreferencesAndEnforcesProfileLimit() throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.directory) }
        var saved = SessionSettings()
        saved.gainDB = -44
        try store.save(saved)
        let model = AppModel(storage: store, terminal: true)
        model.devices = [OutputDevice(id: 0, uid: "demo", name: "USB DAC", transport: 0)]
        try TerminalPlan(options).configure(model)
        XCTAssertEqual(model.settings.gainDB, -44)
        XCTAssertEqual(model.sessionDurationSeconds, 32400)
        try model.saveEarphone(id: nil, name: "Test", targetMinutes: 60, captureSetup: false, maximumGainDB: -50)
        try TerminalPlan(options + ["--gain", "-30"]).configure(model)
        XCTAssertEqual(model.settings.gainDB, -50)
        model.state = .playing
        XCTAssertThrowsError(try TerminalPlan(options).configure(model))
        model.state = .idle
        model.shutdown()
        XCTAssertNil(try store.loadUI())
        XCTAssertEqual(try store.load(), saved)
    }
}
