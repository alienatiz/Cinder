import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp
@testable import CinderPlatform

final class TerminalControlTests: XCTestCase {
    @MainActor func testConcurrentClientsReceiveTheirOwnRepliesWithoutWaitingForTimeout() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        var handled = 0
        let server = try TerminalPort(directory: dir) { command in
            guard case .start(let name) = command else { throw CinderError.deviceChanged }
            handled += 1
            return name
        }
        defer { withExtendedLifetime(server) {} }

        let requests = 100
        try await withThrowingTaskGroup(of: Void.self) { group in
            for client in 0..<4 {
                group.addTask {
                    for index in 0..<requests {
                        let token = "Mock \(client)-\(index)"
                        let start = ContinuousClock.now
                        let reply = try TerminalPort.send(["start", "--device", token], directory: dir)
                        guard reply == token, start.duration(to: .now) < .seconds(2) else {
                            XCTFail("Missing, misdirected or delayed reply for \(token)")
                            return
                        }
                    }
                }
            }
            try await group.waitForAll()
        }
        XCTAssertEqual(handled, 4 * requests)
    }

    @MainActor func testLocalRequestsControlOnlyTheOwningModel() async throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let dir = store.directory.appendingPathComponent("Terminal")
        let model = AppModel(storage: store, terminal: true)
        defer {
            model.shutdown()
            try? FileManager.default.removeItem(at: store.directory)
        }
        model.devices = [OutputDevice(id: 0, uid: "test", name: "Test DAC", transport: 0)]
        model.selectedUID = "test"
        model.settings.hours = 9
        model.state = .playing
        try model.listenForTerminalCommands()
        try model.listenForTerminalCommands()
        let report = try await Task.detached { try TerminalPort.send(["status"], directory: dir) }.value
        XCTAssertTrue(report.hasPrefix("playing  00:00:00 / 09:00:00"))
        XCTAssertTrue(report.hasSuffix("Test DAC"))
        let paused = try await Task.detached { try TerminalPort.send(["pause"], directory: dir) }.value
        XCTAssertTrue(paused.hasPrefix("pausing"))
        model.state = .paused
        do {
            _ = try await Task.detached { try TerminalPort.send(["pause"], directory: dir) }.value
            XCTFail("A second pause must not toggle resume")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("Cannot change"))
        }
        XCTAssertEqual(model.state, .paused)
        let stopped = try await Task.detached { try TerminalPort.send(["stop"], directory: dir) }.value
        XCTAssertTrue(stopped.hasPrefix("idle"))
        model.shutdown()
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("control").path))
        XCTAssertThrowsError(try TerminalPort.send(["status"], directory: dir))
    }

    @MainActor func testStartChecksOutputGainAndBusyStateBeforePreparation() throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store, terminal: true)
        defer {
            model.shutdown()
            try? FileManager.default.removeItem(at: store.directory)
        }
        model.devices = [OutputDevice(id: 0, uid: "test", name: "Test DAC", transport: 0)]
        model.selectedUID = "test"
        model.settings.program = .pink
        XCTAssertThrowsError(try model.controlBurnIn(.start("Other")))
        XCTAssertThrowsError(try model.controlBurnIn(.resume))
        XCTAssertThrowsError(try model.controlBurnIn(.stop))
        model.settings.gainDB = -10
        XCTAssertThrowsError(try model.controlBurnIn(.start("Test DAC")))
        model.settings.gainDB = -40
        model.armed = Date().addingTimeInterval(3600)
        XCTAssertEqual(try model.controlBurnIn(.status), "scheduled")
        XCTAssertThrowsError(try model.controlBurnIn(.start("Test DAC")))
        XCTAssertThrowsError(try model.controlBurnIn(.stop))
        XCTAssertNotNil(model.armed)
        model.cancelSchedule()
        // Cancel in this same actor turn, before asynchronous audio preparation can run.
        XCTAssertTrue(try model.controlBurnIn(.start("Test DAC")).hasPrefix("preparing"))
        XCTAssertThrowsError(try model.controlBurnIn(.start("Test DAC")))
        XCTAssertTrue(try model.controlBurnIn(.stop).hasPrefix("idle"))
    }

    @MainActor func testStopDuringSplitRestEndsTheActivePlanOnlyOnce() throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.settings.playbackPlan = PlaybackPlan(mode: .split40, sessionMinutes: 60, restMinutes: 30)
        model.beginSessionRecord()
        var run = try PlaybackPlanRun(plan: model.settings.selectedPlan, customMinutes: 60, program: .fullCycle)
        run.finishSession(at: Date())
        model.planRun = run
        model.armed = run.nextStart
        model.state = .completed
        XCTAssertEqual(try model.controlBurnIn(.status), "resting")
        XCTAssertTrue(try model.controlBurnIn(.stop).hasPrefix("idle"))
        XCTAssertNil(model.armed)
        XCTAssertEqual(model.planRun?.phase, .cancelled)
        XCTAssertThrowsError(try model.controlBurnIn(.stop))
        XCTAssertEqual(model.sessionHistory.records.map(\.outcome), [.stopped])
    }

    @MainActor func testRejectsSharedControlDirectory() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        XCTAssertThrowsError(try TerminalPort(directory: dir) { _ in "idle" })
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("control").path))
    }

    @MainActor func testWindowRequestsOnlyNavigateTheSessionOwner() async throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        let directory = store.directory.appendingPathComponent("Terminal")
        let absent = try TerminalPort.sendIfRunning(["ui"], directory: directory)
        XCTAssertNil(absent)
        XCTAssertThrowsError(try model.controlBurnIn(.window(.main)))
        var requests: [TerminalWindow] = []
        model.presentWindow = { [weak model] request in
            requests.append(request)
            model?.selectWindow(request)
        }
        try model.listenForTerminalCommands()
        model.state = .paused
        model.snapshot.elapsed = 321
        model.selectedUID = "dac"
        model.beginSessionRecord()
        let session = model.sessionRecorder?.record.id
        let settings = model.settings
        let steps: [([String], TerminalWindow, Int)] = [
            (["ui", "music"], .music, 1), (["ui", "theme"], .theme, 3),
            (["ui", "settings"], .settings, 3), (["ui", "output"], .output, 2),
            (["compact"], .compact, 2), (["hide"], .hide, 2),
            (["ui"], .main, 2), (["ui", "quick"], .quick, 0)
        ]
        for (args, destination, tab) in steps {
            let reply = try await Task.detached { try TerminalPort.send(args, directory: directory) }.value
            XCTAssertEqual(reply, destination.rawValue)
            XCTAssertEqual(requests.last, destination)
            XCTAssertEqual(model.tab, tab)
            XCTAssertEqual(model.editingTheme, destination == .theme)
            XCTAssertEqual(model.state, .paused)
            XCTAssertEqual(model.snapshot.elapsed, 321)
            XCTAssertEqual(model.settings, settings)
            XCTAssertEqual(model.selectedUID, "dac")
            XCTAssertEqual(model.sessionRecorder?.record.id, session)
        }
        XCTAssertEqual(requests.count, steps.count)
    }

    func testOnlyExplicitCommandsAreAllowed() throws {
        XCTAssertEqual(try TerminalControl(["resume"]), .resume)
        XCTAssertEqual(try TerminalControl(["start", "--device", "USB DAC"]), .start("USB DAC"))
        for args in [[""], ["ui", "hide"], ["ui", "unknown"], ["ui", "music", "more"], ["compact", "stop"], ["start"], ["stop", "all"], ["run"], ["start", "--gain", "0"], ["quit"]] {
            XCTAssertThrowsError(try TerminalControl(args))
        }
    }
}
