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
