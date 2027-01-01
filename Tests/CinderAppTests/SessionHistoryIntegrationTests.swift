import XCTest
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class SessionHistoryIntegrationTests: XCTestCase {
    @MainActor func testResultUsesFinishedRecordAcrossSplitSessionsAndDismissal() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: root))
        defer { model.shutdown(); try? FileManager.default.removeItem(at: root) }
        model.settings.playbackPlan = PlaybackPlan(mode: .split40, sessionMinutes: 1200, restMinutes: 10)
        model.beginSessionRecord(uptime: 0)
        var sample = AudioSnapshot()
        sample.elapsed = 72000; sample.sound = 60000
        model.state = .playing
        model.updateSessionRecord(snapshot: sample, uptime: 72000)
        model.sessionRecorder?.completeSession()
        XCTAssertNil(model.finishedSession)
        model.updateSessionRecord(snapshot: sample, uptime: 144000)
        model.sessionRecorder?.completeSession()
        model.finishSessionRecord(.completed, uptime: 144001)
        let result = try XCTUnwrap(model.finishedSession)
        XCTAssertEqual(result.outcome, .completed)
        XCTAssertEqual(result.completedSessions, 2)
        XCTAssertEqual(result.signalSeconds, 120000)
        XCTAssertEqual(result.cycleRestSeconds, 24000)
        model.finishedSession = nil
        XCTAssertEqual(model.sessionHistory.records.first, result)
        model.beginSessionRecord()
        model.finishSessionRecord(.stopped)
        XCTAssertEqual(model.finishedSession?.outcome, .stopped)
        model.beginSessionRecord()
        XCTAssertNil(model.finishedSession)
    }

    @MainActor func testStopPreparingAndPausedRecordsOutcomeAndPersistsOnQuit() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = SettingsStore(directory: root)
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: root) }
        model.beginSessionRecord(); model.state = .preparing; model.stop()
        XCTAssertEqual(model.sessionHistory.records.first?.outcome, .stopped)
        model.beginSessionRecord(); model.state = .paused
        var sample = AudioSnapshot(); sample.elapsed = 120; sample.sound = 90
        model.updateSessionRecord(snapshot: sample, force: true)
        model.stop()
        model.historyWriter.flush()
        let records = try SessionHistoryStore(directory: root).load().records
        XCTAssertEqual(records.count, 2)
        XCTAssertTrue(records.allSatisfy { $0.outcome == .stopped })
        XCTAssertEqual(records.first?.elapsedSeconds, 120)
        XCTAssertEqual(records.first?.signalSeconds, 90)
        XCTAssertNil(model.sessionRecorder)
    }
    @MainActor func testDeviceFailureAndMissedRestPreserveRecordedProgress() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: root))
        defer { model.shutdown(); try? FileManager.default.removeItem(at: root) }
        model.beginSessionRecord(); model.state = .playing
        var sample = AudioSnapshot(); sample.elapsed = 200; sample.sound = 150
        model.updateSessionRecord(snapshot: sample)
        model.fail(CinderError.deviceChanged)
        XCTAssertEqual(model.finishedSession?.outcome, .deviceChanged)
        XCTAssertEqual(model.sessionHistory.records.first?.outcome, .deviceChanged)
        XCTAssertEqual(model.sessionHistory.records.first?.elapsedSeconds, 200)
        model.settings.playbackPlan = PlaybackPlan(mode: .split40, sessionMinutes: 60, restMinutes: 0)
        model.beginSessionRecord()
        var run = try PlaybackPlanRun(plan: model.settings.selectedPlan, customMinutes: 60, program: .fullCycle)
        run.finishSession(at: Date().addingTimeInterval(-120))
        model.planRun = run; model.armed = run.nextStart; model.state = .completed
        model.checkSchedule()
        XCTAssertEqual(model.sessionHistory.records.first?.outcome, .missedSchedule)
        XCTAssertNil(model.armed)
        XCTAssertNil(model.sessionRecorder)
    }
    @MainActor func testInterruptedRecoveryAndCorruptFileDoNotStartOrOverwrite() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = SettingsStore(directory: root)
        let historyStore = SessionHistoryStore(directory: root)
        var history = SessionHistory()
        history.upsert(SessionRecord(startedAt: Date(), outputName: "Old output", settings: SessionSettings()))
        try historyStore.save(history)
        let restored = AppModel(storage: storage)
        XCTAssertEqual(restored.finishedSession?.outcome, .interrupted)
        XCTAssertEqual(restored.sessionHistory.records.first?.outcome, .interrupted)
        XCTAssertEqual(restored.state, .idle); XCTAssertNil(restored.armed)
        restored.shutdown()
        let bad = Data("corrupted".utf8); try bad.write(to: historyStore.file)
        let model = AppModel(storage: storage)
        model.beginSessionRecord(); model.finishSessionRecord(.stopped); model.shutdown()
        XCTAssertNotNil(model.historyError)
        XCTAssertEqual(try Data(contentsOf: historyStore.file), bad)
        XCTAssertEqual(model.sessionHistory.records.count, 1)
    }
    @MainActor func testUnreadableProfileLimitsBlockPlaybackUntilHistoryIsRestored() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SettingsStore(directory: root)
        let history = SessionHistoryStore(directory: root)
        var settings = SessionSettings()
        settings.keepAwake = false
        settings.program = .pink
        settings.gainDB = -30
        try store.save(settings)
        let dac = OutputDevice(id: 0, uid: "mock", name: "Test DAC", transport: 0)
        let first = AppModel(storage: store, terminal: true)
        first.devices = [dac]
        first.selectedUID = dac.uid
        XCTAssertTrue(first.canStart)
        try first.saveEarphone(id: nil, name: "IEM", targetMinutes: 60, captureSetup: true, maximumGainDB: -53)
        first.shutdown()
        let original = try Data(contentsOf: history.file)
        let damaged = Data(original.dropLast(3))
        try damaged.write(to: history.file)
        let model = AppModel(storage: store, terminal: true)
        model.devices = [dac]
        model.selectedUID = dac.uid
        model.scheduleDate = Date().addingTimeInterval(3600)
        XCTAssertFalse(model.canStart)
        XCTAssertFalse(model.canPerformPrimaryPlaybackAction)
        XCTAssertFalse(model.canCheckOutput)
        let issue = try XCTUnwrap(model.startIssue)
        model.start()
        XCTAssertEqual(model.state, .idle)
        XCTAssertNil(model.sessionRecorder)
        XCTAssertEqual(model.error, issue)
        model.error = nil
        model.checkOutput()
        XCTAssertFalse(model.checkingOutput)
        XCTAssertEqual(model.error, issue)
        model.error = nil
        model.setSchedule()
        XCTAssertNil(model.armed)
        XCTAssertEqual(model.error, issue)
        model.error = nil
        XCTAssertThrowsError(try model.checkQuickReadiness())
        model.settings.musicSource = .preset
        model.openPlayer()
        for _ in 0..<100 where model.musicTransport.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNotNil(model.musicTransport.source)
        XCTAssertFalse(model.musicTransport.canPlay)
        model.shutdown()
        XCTAssertEqual(try Data(contentsOf: history.file), damaged)
        try original.write(to: history.file)
        let restored = AppModel(storage: store, terminal: true)
        defer { restored.shutdown() }
        restored.devices = [dac]
        restored.selectedUID = dac.uid
        XCTAssertEqual(restored.settings.gainDB, -53)
        XCTAssertTrue(restored.canStart)
        XCTAssertTrue(restored.canCheckOutput)
    }

    @MainActor func testSessionDatesFollowAppLanguageAndKeepSecondsInSummaries() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: root))
        defer { model.shutdown(); try? FileManager.default.removeItem(at: root) }
        let date = Date(timeIntervalSince1970: 1_781_234_567)
        let record = SessionRecord(startedAt: date, outputName: "DAC", settings: SessionSettings())
        for language in ["ko", "ja", "en"] {
            model.language = language
            let locale = Locale(identifier: language)
            let short = date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale))
            let precise = date.formatted(Date.FormatStyle(date: .abbreviated, time: .standard).locale(locale))
            XCTAssertEqual(model.sessionDate(date), short)
            XCTAssertTrue(model.sessionSummary(record).contains(precise))
        }
    }

    @MainActor func testSummaryIncludesWaitsAndExcludesMusicPathsAndDeviceUID() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: root))
        defer { model.shutdown(); try? FileManager.default.removeItem(at: root) }
        model.language = "en"; model.selectedUID = "secret-device-uid"; model.music = ["/private/song.flac"]
        model.beginSessionRecord(); model.finishSessionRecord(.appQuit)
        let record = try XCTUnwrap(model.sessionHistory.records.first)
        let text = model.sessionSummary(record)
        XCTAssertTrue(text.contains("App quit")); XCTAssertTrue(text.contains("Signal stages"))
        XCTAssertTrue(text.contains("Paused time")); XCTAssertTrue(text.contains("App gain range"))
        XCTAssertFalse(text.contains(model.selectedUID)); XCTAssertFalse(text.contains("/private/song.flac"))
    }
}
