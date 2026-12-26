import XCTest
import CinderStorage
@testable import CinderApp

final class SpectrumDisplayTests: XCTestCase {
    @MainActor func testSpectrumFollowsTheVisibleMeterAndClearsOnPauseOrWindowClose() {
        let storage = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: storage)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: storage.directory) }
        model.mainWindowVisible(true)
        model.showsSpectrum = true
        XCTAssertFalse(model.spectrumVisible)
        model.state = .playing
        XCTAssertTrue(model.spectrumVisible)
        model.spectrumDisplay.levels = [-30]
        model.tab = 2
        XCTAssertTrue(model.spectrumVisible)
        XCTAssertEqual(model.spectrumDisplay.levels, [-30])
        model.tab = 1
        XCTAssertFalse(model.spectrumVisible)
        XCTAssertTrue(model.spectrumDisplay.levels.isEmpty)
        model.tab = 0
        model.spectrumDisplay.levels = [-25]
        model.state = .paused
        XCTAssertFalse(model.spectrumVisible)
        XCTAssertTrue(model.spectrumDisplay.levels.isEmpty)
        model.state = .playing
        model.spectrumDisplay.levels = [-18]
        model.mainWindowVisible(false)
        XCTAssertFalse(model.spectrumVisible)
        XCTAssertTrue(model.spectrumDisplay.levels.isEmpty)
        model.mainWindowVisible(true)
        model.spectrumDisplay.levels = [-45]
        model.showsSpectrum = false
        XCTAssertFalse(model.spectrumVisible)
        XCTAssertTrue(model.spectrumDisplay.levels.isEmpty)
    }
}
