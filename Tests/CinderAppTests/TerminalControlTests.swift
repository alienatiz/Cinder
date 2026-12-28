import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp
@testable import CinderPlatform

final class TerminalControlTests: XCTestCase {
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

    @MainActor func testRejectsSharedControlDirectory() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        XCTAssertThrowsError(try TerminalPort(directory: dir) { _ in "idle" })
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("control").path))
    }

    func testOnlyExplicitCommandsAreAllowed() throws {
        XCTAssertEqual(try TerminalControl(["resume"]), .resume)
        XCTAssertEqual(try TerminalControl(["start", "--device", "USB DAC"]), .start("USB DAC"))
        for args in [[""], ["start"], ["stop", "all"], ["run"], ["start", "--gain", "0"], ["quit"]] {
            XCTAssertThrowsError(try TerminalControl(args))
        }
    }
}
