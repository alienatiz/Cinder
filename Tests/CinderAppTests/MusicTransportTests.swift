import XCTest
import AVFoundation
@testable import CinderAudio
import SwiftUI
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class MusicTransportTests: XCTestCase {
    @MainActor func testPlayerGainStepsFitAndRespectProfileWithoutChangingBurnInGain() throws {
        _ = NSApplication.shared
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        try model.saveEarphone(id: nil, name: "IEM", targetMinutes: 60, captureSetup: false, maximumGainDB: -42)
        let player = model.musicTransport
        player.open(model, tracks: [], selected: 0)
        let prior = model.settings.gainDB
        player.setGain(player.gain + 1)
        XCTAssertEqual(player.gain, -42)
        player.setGain(player.gain - 1)
        XCTAssertEqual(player.gain, -43)
        player.setGain(GainPolicy.minimum - 1)
        XCTAssertEqual(player.gain, GainPolicy.minimum)
        XCTAssertEqual(model.settings.gainDB, prior)
        for language in ["en", "ko", "ja"] {
            model.language = language
            let host = NSHostingView(rootView: PlayerGainControl(model: model, transport: player).controlSize(.large))
            let minimum = host.fittingSize
            XCTAssertLessThanOrEqual(minimum.width, 388, language)
            XCTAssertLessThanOrEqual(minimum.height, 38, language)
        }
    }

    @MainActor func testPlaylistSourcePickerLeavesRoomForPlayerButton() throws {
        _ = NSApplication.shared
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.music = (1...4).map { "/test/Track-\($0).flac" }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1124, height: 536),
                              styleMask: .borderless, backing: .buffered, defer: false)
        defer { window.contentView = nil }
        func sourcePicker(in view: NSView) -> NSSegmentedControl? {
            if let picker = view as? NSSegmentedControl { return picker }
            for child in view.subviews {
                if let picker = sourcePicker(in: child) { return picker }
            }
            return nil
        }
        for language in ["ko", "en", "ja"] {
            model.language = language
            for source in MusicSource.allCases {
                model.settings.musicSource = source
                let host = NSHostingView(rootView: AdvancedMusicView(model: model)
                    .buttonStyle(PlaybackButtonStyle()).frame(width: 1124, height: 536))
                window.contentView = host
                for selection in [Set<String>(), Set(model.music)] {
                    model.selectedMusic = selection
                    host.layoutSubtreeIfNeeded()
                    window.displayIfNeeded()
                    let picker = try XCTUnwrap(sourcePicker(in: host))
                    XCTAssertEqual(picker.segmentCount, 2)
                    XCTAssertGreaterThan(picker.bounds.width, 0)
                    let frame = picker.convert(picker.bounds, to: host)
                    XCTAssertEqual(frame.midX, host.bounds.midX, accuracy: 1)
                    XCTAssertGreaterThan(frame.minX, host.bounds.width / 4)
                }
            }
        }
    }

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
        model.tab = 1
        model.openPlayer()
        XCTAssertFalse(model.isLocked)
        XCTAssertTrue(model.canCheckOutput)
        XCTAssertEqual(player.queue.count, 7)
        XCTAssertEqual(player.queue[player.index].title, "Balanced")
        XCTAssertEqual(player.gain, -30)
        player.setGain(-45)
        XCTAssertEqual(player.gain, -45)
        // A pending automatic advance owns the output even before the next file opens.
        player.select(1, autoplay: true)
        XCTAssertTrue(model.isLocked)
        XCTAssertFalse(model.canStart)
        XCTAssertFalse(model.canCheckOutput)
        XCTAssertTrue(model.canStop)
        XCTAssertFalse(model.canPerformPrimaryPlaybackAction)
        XCTAssertEqual(model.menuBarStatus(elapsed: 0).label, model.t("Music player"))
        XCTAssertEqual(CompactClock(model: model, now: .now).label, player.title)
        model.start()
        model.checkOutput()
        model.setSchedule()
        XCTAssertNil(model.sessionRecorder)
        XCTAssertFalse(model.checkingOutput)
        XCTAssertNil(model.armed)
        model.stop()
        XCTAssertFalse(model.isLocked)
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
            let host = NSHostingView(rootView: MusicView(model: model).frame(width: 1124))
            XCTAssertLessThanOrEqual(host.fittingSize.height, 640)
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

    @MainActor func testMusicTabOpensPlayerAndKeepsPositionAcrossAdvancedAndTabChanges() async throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.mainWindowVisible(true)
        model.settings.musicSource = .library
        model.tab = 1
        XCTAssertTrue(model.playerHome)
        XCTAssertTrue(model.playerCommands)
        model.openPlayer()
        let player = model.musicTransport
        XCTAssertEqual(player.queue.count, 7)
        XCTAssertTrue(model.music.isEmpty)
        player.select(4, autoplay: false)
        for _ in 0..<100 where player.busy { try await Task.sleep(for: .milliseconds(10)) }
        player.seek(2)
        model.musicAdvanced = true
        XCTAssertFalse(model.playerHome)
        XCTAssertFalse(model.playerCommands)
        model.tab = 2
        model.tab = 1
        XCTAssertTrue(model.playerHome)
        model.openPlayer()
        XCTAssertEqual(player.index, 4)
        XCTAssertEqual(player.position, 2)
        XCTAssertFalse(player.active)
        player.setGain(-12)
        model.selectedUID = "another-output"
        XCTAssertEqual(player.gain, -30)
        player.setGain(-12)
        try model.saveEarphone(id: nil, name: "New pair", targetMinutes: 600, captureSetup: false, maximumGainDB: -35)
        XCTAssertEqual(player.gain, -35)
        model.armed = Date()
        XCTAssertFalse(model.playerCommands)
        XCTAssertFalse(player.canPlay)
        model.armed = nil
        model.musicAdvanced = true
        model.settings.musicSource = .preset
        model.settings.musicPreset = .classic
        model.openPlayer()
        XCTAssertTrue(model.playerHome)
        XCTAssertEqual(player.title, PresetMusic.classic.label)
        model.mainWindowVisible(false)
        XCTAssertTrue(model.playerCommands)
        XCTAssertTrue(model.playerLoaded)
        XCTAssertFalse(player.playing)
    }

    @MainActor func testBackgroundPlaybackSurvivesWindowChangesAndStopsOnQuit() async throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 384000, channels: 2))
        var engines: [CinderAudio.MusicPlayer] = []
        let player = MusicTransport { source, _, gain in
            let engine = try CinderAudio.MusicPlayer(track: source, output: nil, offline: format, gain: gain)
            engines.append(engine)
            return engine
        }
        let model = AppModel(storage: store, musicTransport: player)
        defer { try? FileManager.default.removeItem(at: store.directory) }
        model.devices = [OutputDevice(id: 0, uid: "offline", name: "Test DAC", transport: 0)]
        model.selectedUID = "offline"
        model.settings.musicSource = .preset
        model.tab = 1
        model.mainWindowVisible(true)
        model.openPlayer()
        for _ in 0..<100 where player.busy { try await Task.sleep(for: .milliseconds(10)) }
        player.seek(2)
        player.toggle()
        XCTAssertTrue(player.playing)
        model.active(false)
        model.mainWindowVisible(false)
        XCTAssertTrue(model.isLocked)
        XCTAssertFalse(model.canStart)
        let engine = try XCTUnwrap(engines.first)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096))
        XCTAssertEqual(try engine.renderOffline(buffer), .success)
        XCTAssertGreaterThan(engine.position, 2)
        model.performPrimaryPlaybackAction()
        XCTAssertEqual(player.phase, .paused)
        XCTAssertEqual(model.primaryPlaybackTitle, "Resume")
        model.mainWindowVisible(true)
        model.openPlayer()
        XCTAssertEqual(player.phase, .paused)
        model.mainWindowVisible(false)
        model.performPrimaryPlaybackAction()
        XCTAssertTrue(player.playing)
        XCTAssertEqual(engines.count, 1)
        let next = (player.index + 1) % player.queue.count
        player.select(next, autoplay: true)
        model.mainWindowVisible(false)
        for _ in 0..<100 where player.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(player.playing)
        XCTAssertEqual(player.index, next)
        XCTAssertEqual(engines.count, 2)
        model.mainWindowVisible(true)
        model.openPlayer()
        XCTAssertTrue(player.playing)
        XCTAssertEqual(engines.count, 2)
        model.mainWindowVisible(false)
        model.shutdown()
        XCTAssertFalse(player.active)
        XCTAssertTrue(player.queue.isEmpty)
        XCTAssertFalse(model.playerLoaded)
        XCTAssertTrue(model.sessionHistory.records.isEmpty)
    }

    @MainActor func testMenuBarMusicControlsSkipAndRestartWithoutStartingBurnIn() async throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2))
        let player = MusicTransport { source, _, gain in
            try CinderAudio.MusicPlayer(track: source, output: nil, offline: format, gain: gain)
        }
        let model = AppModel(storage: store, musicTransport: player)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.devices = [OutputDevice(id: 0, uid: "test", name: "Reference USB DAC", transport: 0)]
        model.selectedUID = "test"
        model.settings.musicSource = .preset
        model.settings.musicPreset = .classic
        model.mainWindowVisible(false)
        XCTAssertFalse(model.showsMusicControls)
        model.chooseMusicControls(true)
        XCTAssertTrue(model.playerCommands)
        XCTAssertEqual(model.tab, 0)
        for _ in 0..<100 where player.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(player.active)
        XCTAssertEqual(player.index, 0)
        player.skip(-1)
        XCTAssertEqual(player.index, 0)
        player.toggle()
        XCTAssertTrue(player.playing)
        model.chooseMusicControls(false)
        XCTAssertTrue(model.showsMusicControls)
        player.skip(1)
        XCTAssertTrue(model.isLocked)
        for _ in 0..<100 where player.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(player.playing)
        XCTAssertEqual(player.index, 1)
        player.toggle()
        XCTAssertEqual(player.phase, .paused)
        player.skip(-1)
        for _ in 0..<100 where player.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(player.playing)
        XCTAssertTrue(model.showsMusicControls)
        XCTAssertEqual(player.index, 0)
        player.toggle()
        player.seek(5)
        XCTAssertEqual(player.position, 5)
        model.stop()
        XCTAssertTrue(model.showsMusicControls)
        XCTAssertTrue(model.playerCommands)
        XCTAssertEqual(player.position, 0)
        player.toggle()
        XCTAssertTrue(player.playing)
        player.stopPlayback()
        model.selectMusicTabIfNeeded()
        XCTAssertTrue(model.playerHome)
        model.chooseMusicControls(false)
        XCTAssertFalse(model.showsMusicControls)
        XCTAssertFalse(model.playerCommands)
        model.armed = Date()
        model.chooseMusicControls(true)
        XCTAssertFalse(model.showsMusicControls)
        player.toggle()
        XCTAssertFalse(player.playing)
        XCTAssertNil(model.sessionRecorder)
        XCTAssertTrue(model.sessionHistory.records.isEmpty)
    }

    @MainActor func testNoAutoplayWhenOpeningAndClosingPlayerOrChangingDevice() async throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.settings.musicSource = .library
        model.music = ["/does-not-exist/a.wav", "/does-not-exist/b.wav"]
        model.armed = Date()
        model.openPlayer()
        XCTAssertFalse(model.playerLoaded)
        model.armed = nil
        model.openPlayer(path: model.music[1])
        XCTAssertEqual(model.musicTransport.index, 1)
        XCTAssertFalse(model.musicTransport.playing)
        model.mainWindowVisible(false)
        for _ in 0..<100 where model.musicTransport.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(model.playerLoaded)
        XCTAssertFalse(model.musicTransport.active)
        XCTAssertNil(model.musicTransport.source)
        XCTAssertFalse(model.musicTransport.busy)
        XCTAssertTrue(model.selectedMusic.isEmpty)
    }
}
