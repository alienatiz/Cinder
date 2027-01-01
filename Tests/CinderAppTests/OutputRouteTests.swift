import XCTest
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class OutputRouteTests: XCTestCase {
    private let dac = OutputDevice(id: 0, uid: "test-dac", name: "DAC", transport: 0)
    private let speaker = OutputDevice(id: 0, uid: "test-speaker", name: "Speakers", transport: 0)

    @MainActor private func withModel(_ body: (AppModel) throws -> Void) rethrows {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.devices = [dac]
        model.selectedUID = dac.uid
        try body(model)
    }

    @MainActor func testSystemOutputChangesDoNotMoveThePinnedDevice() {
        withModel { model in
            model.state = .playing
            for output in [SystemOutput(id: 2, name: "Speakers"), nil, SystemOutput(id: 4, name: "Display")] {
                model.updateSystemOutput(output)
                XCTAssertEqual(model.systemOutput, output)
                XCTAssertEqual(model.device, dac)
                XCTAssertEqual(model.state, .playing)
                XCTAssertTrue(model.outputRouteDescription.contains(dac.name))
                XCTAssertTrue(model.outputRouteDescription.contains(output?.name ?? model.t("Not reported")))
            }
            model.state = .idle
        }
    }

    @MainActor func testRouteHistorySeparatesDefaultChangesFromDisconnects() throws {
        try withModel { model in
            model.updateSystemOutput(SystemOutput(id: 2, name: "Speakers"))
            XCTAssertTrue(model.routeEvents.isEmpty)
            model.state = .playing
            let external = SystemOutput(id: 4, name: "Display")
            model.updateSystemOutput(external)
            model.updateSystemOutput(external)
            model.updateSystemOutput(SystemOutput(id: 4, name: "Renamed"))
            XCTAssertEqual(model.routeEvents.count, 1)
            XCTAssertEqual(model.routeEvents.first?.from, "Speakers")
            XCTAssertEqual(model.routeEvents.first?.to, "Display")
            model.updateDevices([speaker])
            model.updateDevices([speaker])
            XCTAssertEqual(model.routeEvents.map(\.kind), [.disconnected, .systemChanged])
            XCTAssertEqual(model.routeEvents.map(\.selected), ["DAC", "DAC"])
            let json = try JSONEncoder().encode(model.routeEvents)
            XCTAssertFalse(String(decoding: json, as: UTF8.self).contains(dac.uid))
            let saved = model.routeEvents
            model.routeEvents = []
            model.loadRouteHistory()
            XCTAssertEqual(model.routeEvents, saved)
            model.saveRouteChange(nil)
            model.loadRouteHistory()
            XCTAssertTrue(model.routeEvents.isEmpty)
        }
    }

    @MainActor func testHistoryBoundAndUnreadableLogPreservation() throws {
        try withModel { model in
            for i in 0..<32 { model.saveRouteChange(OutputRouteEvent(.disconnected, selected: String(i))) }
            XCTAssertEqual(model.routeEvents.count, 30)
            XCTAssertEqual(model.routeEvents.last?.selected, "2")
            let file = model.storage.directory.appendingPathComponent("swift-output-routes-v1.json")
            let broken = Data("broken".utf8)
            try broken.write(to: file)
            model.loadRouteHistory()
            model.updateDevices([], readFailed: true)
            XCTAssertEqual(model.routeEvents.first?.kind, .unavailable)
            XCTAssertTrue(model.routeHistoryUnavailable)
            XCTAssertEqual(try Data(contentsOf: file), broken)
        }
    }

    @MainActor func testLossNeverSelectsSpeakersOrRestartsOnReconnect() {
        for state in [PlaybackState.playing, .preparing, .paused] {
            withModel { model in
                model.beginSessionRecord()
                model.state = state
                model.updateDevices([speaker, dac])
                XCTAssertEqual(model.state, state)
                XCTAssertEqual(model.device, dac)
                model.updateDevices([speaker])
                XCTAssertEqual(model.state, .failed)
                XCTAssertEqual(model.finishedSession?.outcome, .deviceChanged)
                XCTAssertNil(model.device)
                model.updateDevices([speaker, dac])
                XCTAssertNil(model.device)
                XCTAssertFalse(model.canStart)
                XCTAssertEqual(model.sessionHistory.records.count, 1)
            }
        }
    }

    @MainActor func testExplicitOutputSelectionAfterDisconnectAllowsQuicksetWithoutRestarting() throws {
        for useCLI in [true, false] {
            try withModel { model in
                model.language = "ko"
                model.beginSessionRecord()
                model.state = .paused
                model.updateDevices([speaker])
                model.updateDevices([speaker, dac])
                XCTAssertThrowsError(try model.controlBurnIn(.quickReady))
                XCTAssertThrowsError(try model.controlBurnIn(.setOutput(.snapshot(dac), expectedUID: "stale")))
                XCTAssertNil(model.device)
                XCTAssertNotNil(model.error)

                model.language = "en"
                if useCLI {
                    _ = try model.controlBurnIn(.setOutput(.snapshot(dac), expectedUID: ""))
                } else {
                    model.error = nil
                    model.selectOutput(dac.uid)
                }
                XCTAssertNil(model.error)
                XCTAssertTrue(try model.controlBurnIn(.status).hasPrefix("idle  "))
                XCTAssertNoThrow(try model.controlBurnIn(.quickReady))
                XCTAssertEqual(model.device, dac)
                XCTAssertNil(model.sessionRecorder)
                XCTAssertNil(model.armed)
                XCTAssertEqual(model.finishedSession?.outcome, .deviceChanged)
                XCTAssertEqual(model.sessionHistory.records.map(\.outcome), [.deviceChanged])
            }
        }
    }

    @MainActor func testReselectingOutputPreservesUnrelatedErrors() throws {
        try withModel { model in
            model.state = .playing
            model.updateDevices([])
            model.updateDevices([dac])
            model.error = "Could not save preferences"
            _ = try model.controlBurnIn(.setOutput(.snapshot(dac)))
            XCTAssertEqual(model.error, "Could not save preferences")
            XCTAssertThrowsError(try model.controlBurnIn(.quickReady))
        }
    }

    @MainActor func testSelectingOutputAfterSplitRestDisconnectLeavesTheNextSessionCancelled() throws {
        try withModel { model in
            let plan = PlaybackPlan(mode: .split40, sessionMinutes: 1, restMinutes: 1)
            model.settings.playbackPlan = plan
            model.settings.program = .pink
            model.beginSessionRecord()
            var run = try PlaybackPlanRun(plan: plan, customMinutes: 1, program: .pink)
            run.finishSession(at: Date())
            model.planRun = run
            model.armed = run.nextStart
            model.state = .completed
            model.updateDevices([])
            model.updateDevices([dac])
            model.selectOutput("")
            XCTAssertNotNil(model.error)
            model.selectOutput(dac.uid)
            XCTAssertNil(model.error)
            XCTAssertEqual(model.state, .idle)
            XCTAssertNil(model.armed)
            XCTAssertEqual(model.planRun?.phase, .cancelled)
            XCTAssertNoThrow(try model.controlBurnIn(.quickReady))
            XCTAssertThrowsError(try model.controlBurnIn(.resume))
        }
    }

    @MainActor func testDisconnectExplainsHowToRecoverInEachLanguage() {
        for language in ["en", "ko", "ja"] {
            withModel { model in
                model.language = language
                model.state = .paused
                model.updateDevices([speaker])
                XCTAssertEqual(model.error, model.t(CinderError.deviceChanged.localizedDescription))
                XCTAssertNotEqual(model.error, CinderError.deviceChanged.localizedDescription)
            }
        }
    }

    @MainActor func testNewInstanceWithSameUIDCancelsSchedule() {
        withModel { model in
            model.armed = Date().addingTimeInterval(3600)
            model.updateDevices([OutputDevice(id: 99, uid: dac.uid, name: dac.name, transport: 0)])
            XCTAssertNil(model.armed)
            XCTAssertNil(model.device)
            XCTAssertEqual(model.state, .failed)
        }
    }

    @MainActor func testDisconnectCancelsPendingOutputCheck() {
        withModel { model in
            model.checkOutput()
            XCTAssertTrue(model.checkingOutput)
            model.updateDevices([speaker])
            XCTAssertFalse(model.checkingOutput)
            XCTAssertNil(model.device)
            XCTAssertTrue(model.sessionHistory.records.isEmpty)
        }
    }
}
