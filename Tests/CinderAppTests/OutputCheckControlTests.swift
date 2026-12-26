import XCTest
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class OutputCheckControlTests: XCTestCase {
    @MainActor func testChannelCheckRequiresStereoAndSharesStopWithoutChangingBurnIn() {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.devices = [OutputDevice(id: 0, uid: "test", name: "DAC", transport: 0)]
        model.selectedUID = "test"
        model.outputDetails = OutputDeviceDetails(manufacturer: nil, sampleRate: 48000, outputChannels: 1, availableSampleRates: [])
        for mode in OutputCheck.allCases where mode.requiresStereo {
            model.checkOutput(mode)
            XCTAssertFalse(model.checkingOutput)
        }
        model.outputDetails = OutputDeviceDetails(manufacturer: nil, sampleRate: 48000, outputChannels: 2, availableSampleRates: [])
        let settings = model.settings
        for mode in OutputCheck.allCases {
            model.checkOutput(mode)
            XCTAssertTrue(model.checkingOutput)
            XCTAssertEqual(model.outputCheck, mode)
            XCTAssertEqual(CompactClock(model: model, now: Date()).label, model.outputCheckLabel)
            model.stop()
            XCTAssertFalse(model.isLocked)
        }
        XCTAssertEqual(model.settings, settings)
        XCTAssertTrue(model.sessionHistory.records.isEmpty)
    }

    @MainActor func testCheckIsExclusiveCancellableAndNeverCreatesARecord() async {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.devices = []
        model.checkOutput()
        XCTAssertFalse(model.checkingOutput)
        model.devices = [OutputDevice(id: 0, uid: "test", name: "Headphones", transport: 0)]
        model.selectedUID = "test"
        for state in [PlaybackState.playing, .paused, .preparing, .stopping] {
            model.state = state
            model.checkOutput()
            XCTAssertFalse(model.checkingOutput)
        }
        model.state = .completed
        model.armed = Date()
        model.checkOutput()
        XCTAssertFalse(model.checkingOutput)
        model.armed = nil
        model.snapshot.elapsed = 90
        let previous = model.settings
        model.checkOutput()
        XCTAssertTrue(model.checkingOutput)
        XCTAssertFalse(model.canStart)
        XCTAssertTrue(model.canStop)
        XCTAssertTrue(model.gainControlsDisabled)
        model.setGain(0)
        model.selectOutput("")
        model.start()
        model.setSchedule()
        model.stop() // Cancel before the preparation task can open a device.
        await Task.yield()
        XCTAssertFalse(model.isLocked)
        XCTAssertNil(model.armed)
        XCTAssertEqual(model.settings, previous)
        XCTAssertEqual(model.selectedUID, "test")
        XCTAssertEqual(model.state, .completed)
        XCTAssertEqual(model.snapshot.elapsed, 90)
        model.checkOutput()
        model.fail(CinderError.deviceChanged)
        XCTAssertFalse(model.isLocked)
        XCTAssertNotNil(model.error)
        XCTAssertNil(model.sessionRecorder)
        XCTAssertTrue(model.sessionHistory.records.isEmpty)
    }
}
