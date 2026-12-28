import XCTest
import CinderCore
import CinderStorage
@testable import CinderAudio
@testable import CinderPlatform
@testable import CinderApp

final class MenuQuickPlayTests: XCTestCase {
    @MainActor private func fixture() throws -> (AppModel, SettingsStore) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = SettingsStore(directory: directory)
        var settings = SessionSettings()
        settings.hours = 8.5; settings.gainDB = -42
        settings.playbackPlan = PlaybackPlan(mode: .split40, sessionMinutes: 180, restMinutes: 30)
        try store.save(settings)
        let model = AppModel(storage: store)
        // No real audio is started and no user preferences are read or written.
        model.devices = [OutputDevice(id: 0, uid: "test-output", name: "Test output", transport: 0)]
        return (model, store)
    }
    @MainActor private func cleanup(_ model: AppModel, _ store: SettingsStore) {
        model.shutdown()
        try? FileManager.default.removeItem(at: store.directory)
    }

    @MainActor func testBoostIsLiveOnlyAndResetsForEachSession() throws {
        let (model, store) = try fixture()
        defer { cleanup(model, store) }
        let initial = model.settings
        let bass = BandBoost(.bass, db: 7)
        XCTAssertEqual(bass.db, 6)
        XCTAssertEqual(BandBoost(.off, db: 6).db, 0)
        for state in [PlaybackState.idle, .preparing, .stopping, .failed, .completed] {
            model.state = state
            model.setBoost(bass)
            XCTAssertEqual(model.boost, BandBoost())
        }
        for end in [PlaybackState.completed, .idle, .failed] {
            model.state = .playing
            model.setBoost(bass)
            XCTAssertEqual(model.boost, bass)
            model.state = .pausing
            model.setBoost(BandBoost())
            XCTAssertEqual(model.boost, bass)
            model.state = .paused
            model.setBoost(BandBoost(.treble, db: 0))
            model.state = .playing
            XCTAssertEqual(model.boost, BandBoost(.treble, db: 1))
            model.state = end
            XCTAssertEqual(model.boost, BandBoost())
        }
        XCTAssertEqual(model.settings, initial)
        XCTAssertEqual(try store.load(), initial)
    }

    @MainActor func testOutputSelectionPersistsWithoutAnyWindow() async throws {
        let (model, store) = try fixture(); defer { cleanup(model, store) }
        model.outputRate = 192000
        model.selectOutput("test-output")
        try await Task.sleep(nanoseconds: 450_000_000)
        XCTAssertEqual(try store.loadUI()?.outputUID, "test-output")
        XCTAssertEqual(model.outputRate, 0) // the synthetic device has no reported rate
        XCTAssertEqual(model.settings.gainDB, -42)
        XCTAssertEqual(model.state, .idle)
        XCTAssertNil(model.armed)
        XCTAssertNil(model.planRun)
        model.selectOutput("disconnected-output")
        XCTAssertEqual(model.selectedUID, "test-output")
    }

    @MainActor func testDurationEditKeepsOtherPreferencesAndDoesNotStart() throws {
        let (model, store) = try fixture(); defer { cleanup(model, store) }
        XCTAssertEqual(model.settings.selectedPlan.mode, .split40)
        XCTAssertEqual(model.settings.hours, 8.5)
        model.settings.gainDB = -55 // unsaved live gain must not be saved by a duration edit
        model.applyMinutes(125)
        XCTAssertEqual(model.settings.selectedPlan.mode, .custom)
        XCTAssertEqual(model.settings.durationMinutes, 125)
        XCTAssertEqual(model.settings.selectedPlan.sessionMinutes, 180)
        XCTAssertEqual(model.settings.selectedPlan.restMinutes, 30)
        XCTAssertEqual(model.settings.gainDB, -55)
        XCTAssertEqual(try store.load().gainDB, -42)
        XCTAssertEqual(try store.load().durationMinutes, 125)
        model.selectPlanMode(.continuous40)
        XCTAssertEqual(model.settings.durationMinutes, 2400)
        XCTAssertEqual(model.settings.customDurationMinutes, 125)
        model.selectPlanMode(.split40)
        XCTAssertEqual(model.settings.plannedSessions.count, 14)
        XCTAssertEqual(model.state, .idle)
        XCTAssertNil(model.armed)
        XCTAssertNil(model.planRun)
    }

    @MainActor func testOutputDetailsClearWithSelectionWithoutChangingGainOrPlayback() throws {
        let (model, store) = try fixture(); defer { cleanup(model, store) }
        model.selectOutput("test-output")
        XCTAssertNotNil(model.outputDetails)
        XCTAssertNil(model.outputDetails?.sampleRate)
        XCTAssertNil(model.outputDetails?.outputChannels)
        model.outputDetails = OutputDeviceDetails(manufacturer: "Previous device", sampleRate: 96000,
                                                 outputChannels: 8, availableSampleRates: [96000...96000])
        model.outputRate = 96000
        model.selectOutput("")
        XCTAssertNil(model.outputDetails)
        XCTAssertEqual(model.outputRate, 0)
        XCTAssertEqual(model.settings.gainDB, -42)
        XCTAssertEqual(model.state, .idle)
        XCTAssertFalse(model.canStart)
    }

    @MainActor func testPlaybackScheduleAndPreparationLockLiteEdits() throws {
        let (model, store) = try fixture(); defer { cleanup(model, store) }
        model.selectOutput("test-output")
        let original = model.settings
        for state in [PlaybackState.preparing, .playing, .pausing, .paused, .stopping] {
            model.state = state
            model.selectOutput(""); model.applyMinutes(60); model.selectPlanMode(.custom)
            model.start() // must not replace the current session
            XCTAssertEqual(model.state, state)
            XCTAssertEqual(model.selectedUID, "test-output")
            XCTAssertEqual(model.settings, original)
            XCTAssertFalse(model.canStart)
        }
        model.state = .idle; model.armed = Date().addingTimeInterval(600)
        model.selectOutput(""); model.applyMinutes(60)
        XCTAssertEqual(model.selectedUID, "test-output")
        XCTAssertEqual(model.settings, original)
        XCTAssertFalse(model.canStart)
        model.armed = nil; model.libraryBusy = true
        model.selectOutput(""); model.applyMinutes(60)
        XCTAssertEqual(model.selectedUID, "test-output")
        XCTAssertEqual(model.settings, original)
        XCTAssertFalse(model.canStart)
    }

    @MainActor func testStartAvailabilityUsesDurationMusicAndDeviceValidation() throws {
        let (model, store) = try fixture(); defer { cleanup(model, store) }
        model.selectOutput("test-output")
        model.applyMinutes(30)
        XCTAssertFalse(model.canStart) // full cycle needs at least an hour
        model.applyMinutes(60)
        XCTAssertTrue(model.canStart)
        model.settings.program = .music
        XCTAssertFalse(model.canStart) // no external tracks selected
        model.settings.musicSource = .preset
        XCTAssertTrue(model.canStart)
        model.selectOutput("")
        XCTAssertFalse(model.canStart)
        XCTAssertEqual(model.playbackStatus, model.t("Select an output device first."))
        XCTAssertEqual(model.playbackSymbol, "speaker.slash")
        model.start()
        XCTAssertEqual(model.state, .idle)
        XCTAssertNotNil(model.error)
    }

    @MainActor func testMovingAcrossPagesPreservesUncheckedTracksAndMetadata() throws {
        let (model, store) = try fixture()
        defer { cleanup(model, store) }
        let paths = (0..<100).map { "/test/\($0).flac" }
        model.music = paths
        model.musicInspection = paths.map {
            MusicInspection(path: $0, format: "FLAC", seconds: 240, sampleRate: 96000,
                            channels: 2, bits: 24, issue: nil, detail: "")
        }
        model.selectedMusic = Set(paths).subtracting([paths[5]])
        model.moveMusic(paths[4], offset: 1)
        XCTAssertEqual(Array(model.playbackMusic[4...5]), [paths[6], paths[4]])
        XCTAssertEqual(model.music[5], paths[5])
        XCTAssertEqual(model.musicInspection.map(\.path), model.music)
        XCTAssertEqual(model.musicSeconds, 99 * 240)
        model.moveMusic(paths[4], offset: -1)
        XCTAssertEqual(model.music, paths)
        XCTAssertEqual(model.musicInspection.map(\.path), paths)
    }

    @MainActor func testStartGuidanceTracksCustomDurationAndPlaylistIndependently() throws {
        let (model, store) = try fixture()
        defer { cleanup(model, store) }
        model.selectOutput("test-output")
        model.outputRate = 384000
        let draft = try XCTUnwrap(model.durationIssue(minutes: 30))
        model.applyMinutes(30)
        XCTAssertEqual(model.startIssue, draft)
        XCTAssertFalse(model.canPerformPrimaryPlaybackAction)
        model.settings.program = .music
        XCTAssertEqual(model.startIssue, model.t("Choose tracks or Preset Music in Music."))
        model.musicInspection = [280, 290, 297, 208].enumerated().map { i, seconds in
            MusicInspection(path: "/test/\(i).flac", format: "FLAC", seconds: Double(seconds),
                            sampleRate: 96000, channels: 2, bits: 24, issue: nil, detail: "")
        }
        model.music = model.musicInspection.map(\.path)
        model.selectedMusic = Set(model.music)
        XCTAssertEqual(model.musicSeconds, 1075)
        XCTAssertNil(model.startIssue)
        model.settings.program = .fullCycle
        model.applyMinutes(9 * 60)
        XCTAssertNil(model.durationIssue(minutes: 9 * 60))
        XCTAssertEqual(model.outputPlan?.render, 384000)
        XCTAssertEqual(model.musicOutputRate, 384000)
        XCTAssertTrue(model.canStart)
        XCTAssertNil(model.startIssue)
        XCTAssertEqual(model.settings.durationMinutes, 540)
        model.selectedMusic = Set(model.music)
        model.applyMinutes(30)
        model.settings.program = .music
        XCTAssertTrue(model.canStart)
        XCTAssertNil(model.startIssue)
        model.settings.program = .pink
        XCTAssertNil(model.startIssue)
        XCTAssertTrue(model.canStart)
        model.settings.program = .music
        model.selectedMusic = Set(model.music.prefix(2))
        XCTAssertNil(model.startIssue)
        XCTAssertTrue(model.canPerformPrimaryPlaybackAction)
        XCTAssertEqual(model.settings.durationMinutes, 30)
        model.libraryBusy = true
        XCTAssertEqual(model.startIssue, model.t("Checking music…"))
        model.libraryBusy = false
        model.selectOutput("")
        XCTAssertEqual(model.startIssue, model.t("Select an output device first."))
    }

    @MainActor func testSharedControlsFollowPlaybackTransitions() throws {
        let (model, store) = try fixture(); defer { cleanup(model, store) }
        model.selectOutput("test-output")
        let cases: [(PlaybackState, String, Bool, Bool, Bool, Bool)] = [
            // State, primary title, primary enabled, start enabled, pause/resume enabled, stop enabled.
            (.idle, "Start", true, true, false, false),
            (.preparing, "Start", false, false, false, true),
            (.playing, "Pause", true, false, true, true),
            (.pausing, "Start", false, false, false, true),
            (.paused, "Resume", true, false, true, true),
            (.stopping, "Start", false, false, false, false),
            (.completed, "Start", true, true, false, false),
            (.failed, "Start", true, true, false, false)
        ]
        for (state, title, primary, start, pause, stop) in cases {
            model.state = state
            XCTAssertEqual(model.primaryPlaybackTitle, title, state.rawValue)
            XCTAssertEqual(model.canPerformPrimaryPlaybackAction, primary, state.rawValue)
            XCTAssertEqual(model.canStart, start, state.rawValue)
            XCTAssertEqual(model.playbackStatus, model.t(state.rawValue))
            XCTAssertEqual(model.canTogglePause, pause, state.rawValue)
            XCTAssertEqual(model.canStop, stop, state.rawValue)
        }
    }

    @MainActor func testPrimaryActionDoesNotStartWhileUnavailable() throws {
        let (model, store) = try fixture(); defer { cleanup(model, store) }
        model.selectOutput("test-output")
        let original = model.settings
        let target = Date().addingTimeInterval(600)
        model.armed = target
        XCTAssertFalse(model.canPerformPrimaryPlaybackAction)
        XCTAssertFalse(model.canStart)
        XCTAssertEqual(model.playbackStatus, model.t("Waiting for scheduled start — no sound"))
        XCTAssertEqual(model.playbackSymbol, "clock")
        XCTAssertTrue(model.canStop)
        model.performPrimaryPlaybackAction()
        XCTAssertEqual(model.armed, target)
        XCTAssertEqual(model.state, .idle)
        XCTAssertNil(model.planRun)
        model.armed = nil

        model.libraryBusy = true
        XCTAssertFalse(model.canPerformPrimaryPlaybackAction)
        model.performPrimaryPlaybackAction()
        XCTAssertEqual(model.state, .idle)
        model.libraryBusy = false

        model.selectOutput("")
        XCTAssertFalse(model.canPerformPrimaryPlaybackAction)
        model.performPrimaryPlaybackAction()
        XCTAssertEqual(model.state, .idle)
        XCTAssertEqual(model.settings, original)
        XCTAssertNil(model.planRun)

        for state in [PlaybackState.preparing, .pausing, .stopping] {
            model.state = state
            model.performPrimaryPlaybackAction()
            XCTAssertEqual(model.state, state)
        }
    }

    @MainActor func testStopCancelsRestingSplitPlanWithoutLaunchingAnotherSession() throws {
        let (model, store) = try fixture(); defer { cleanup(model, store) }
        model.selectOutput("test-output")
        var run = try PlaybackPlanRun(plan: model.settings.selectedPlan, customMinutes: 510, program: .fullCycle)
        run.finishSession(at: Date())
        model.planRun = run; model.armed = run.nextStart; model.state = .completed
        XCTAssertFalse(model.canStart)
        XCTAssertFalse(model.canPerformPrimaryPlaybackAction)
        XCTAssertEqual(model.playbackStatus, model.t("Resting between sessions"))
        XCTAssertEqual(model.playbackSymbol, "clock")
        XCTAssertTrue(model.canStop)
        model.start()
        XCTAssertEqual(model.planRun, run)
        XCTAssertEqual(model.armed, run.nextStart)
        model.stop()
        XCTAssertEqual(model.planRun?.phase, .cancelled)
        XCTAssertEqual(model.playbackStatus, model.t("idle"))
        XCTAssertEqual(model.playbackSymbol, "flame.fill")
        XCTAssertNil(model.armed)
        XCTAssertFalse(model.isLocked)
        XCTAssertTrue(model.canStart)
        XCTAssertFalse(model.canStop)
    }
}
