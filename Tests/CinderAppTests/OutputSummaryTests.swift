import XCTest
import CoreAudio
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class OutputSummaryTests: XCTestCase {
    @MainActor func testDeviceAndAppFormatsStayDistinct() {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.devices = [OutputDevice(id: 0, uid: "private-uid", name: "DAC", transport: kAudioDeviceTransportTypeUSB)]
        model.selectedUID = "private-uid"
        model.outputDetails = OutputDeviceDetails(manufacturer: nil, sampleRate: 88200, outputChannels: 8,
                                                  availableSampleRates: [44100...192000])
        for language in ["ko", "en", "ja"] {
            model.language = language
            let rate = AppModel.sampleRateText(88200)
            XCTAssertEqual(model.outputSummary, "USB · " + rate + " · " + String(format: model.t("%d ch"), 8))
            XCTAssertEqual(model.deviceRateText, rate)
            XCTAssertNil(model.renderSampleRate)
        }
        model.outputDetails = nil
        XCTAssertEqual(model.outputSummary, "USB")
        XCTAssertNil(model.deviceRateText)
        model.devices = []
        XCTAssertNil(model.outputSummary)
    }

    @MainActor func testSignalFollowsCycleRestsAndMusicFallback() {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.settings.program = .fullCycle
        model.settings.musicSource = .library
        XCTAssertEqual(model.signalName(at: 0), model.t(PlaybackProgram.fullCycle.label))
        model.state = .playing
        XCTAssertEqual(model.signalName(at: 900), model.t("Rest"))
        XCTAssertEqual(model.signalName(at: 1200), model.t("Band-limited noise"))
        XCTAssertEqual(model.signalName(at: 2100), model.t("Pink-like noise"))
        model.settings.musicSource = .preset
        XCTAssertEqual(model.signalName(at: 2100), model.t("Music"))
        model.state = .paused
        XCTAssertEqual(model.signalName(at: 3000), model.t("Gentle sweep"))
        model.settings.program = .pink
        XCTAssertEqual(model.signalName(at: 900), model.t("Pink-like noise"))
    }
}
