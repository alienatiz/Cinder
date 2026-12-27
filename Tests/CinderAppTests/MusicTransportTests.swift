import XCTest
import SwiftUI
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class MusicTransportTests: XCTestCase {
    @MainActor func testPlayerExcludesBurnInAndRestoresControlsWithoutChangingSettings() async throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.devices = [OutputDevice(id: 0, uid: "unconnected", name: "Test", transport: 0)]
        model.selectedUID = "unconnected"
        model.settings.musicSource = .preset
        model.settings.musicPreset = .balanced
        model.settings.gainDB = -12
        let previous = model.settings
        let player = model.musicTransport
        model.openPlayer()
        XCTAssertTrue(model.isLocked)
        XCTAssertFalse(model.canStart)
        XCTAssertFalse(model.canCheckOutput)
        XCTAssertEqual(player.queue.count, 7)
        XCTAssertEqual(player.queue[player.index].title, "Balanced")
        XCTAssertEqual(player.gain, -30)
        player.setGain(-45)
        XCTAssertEqual(player.gain, -45)
        model.start()
        model.checkOutput()
        model.setSchedule()
        XCTAssertNil(model.sessionRecorder)
        XCTAssertFalse(model.checkingOutput)
        XCTAssertNil(model.armed)
        for _ in 0..<100 where player.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(player.source?.sampleRate, 48000)
        player.seek(8)
        XCTAssertEqual(player.position, 8)
        player.toggle()
        XCTAssertFalse(player.playing)
        XCTAssertNotNil(player.issue)
        player.select(0, autoplay: false)
        player.select(2, autoplay: false)
        for _ in 0..<100 where player.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(player.source?.path, player.queue[2].path)
        for language in ["ko", "en", "ja"] {
            model.language = language
            let host = NSHostingView(rootView: MusicPlayerView(model: model, transport: player))
            XCTAssertEqual(host.fittingSize, CGSize(width: 1050, height: 660))
        }
        model.closePlayer()
        XCTAssertFalse(model.isLocked)
        XCTAssertFalse(player.active)
        XCTAssertNil(player.source)
        XCTAssertTrue(player.queue.isEmpty)
        XCTAssertEqual(model.settings, previous)
        XCTAssertTrue(model.sessionHistory.records.isEmpty)
        XCTAssertTrue(model.outputLog.entries.isEmpty)
    }

    @MainActor func testNoAutoplayWhenOpeningAndClosingPlayerOrChangingDevice() async throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.settings.musicSource = .library
        model.music = ["/does-not-exist/a.wav", "/does-not-exist/b.wav"]
        model.armed = Date()
        model.openPlayer()
        XCTAssertFalse(model.showingPlayer)
        model.armed = nil
        model.openPlayer(path: model.music[1])
        XCTAssertEqual(model.musicTransport.index, 1)
        XCTAssertFalse(model.musicTransport.playing)
        model.mainWindowVisible(false)
        await Task.yield()
        XCTAssertFalse(model.showingPlayer)
        XCTAssertNil(model.musicTransport.source)
        XCTAssertFalse(model.musicTransport.busy)
        XCTAssertTrue(model.selectedMusic.isEmpty)
    }
}
