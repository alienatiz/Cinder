import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp

final class PlaybackDiagnosticsIntegrationTests: XCTestCase {
    @MainActor func testManualMarkRequiresCurrentPlaybackAndIsSavedWithTheAutomaticLog() throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let model = AppModel(storage: store)
        model.beginSessionRecord()
        let id = try XCTUnwrap(model.sessionRecorder?.record.id)
        var frame = AudioSnapshot()
        frame.elapsed = 34.25
        frame.sound = 34.25
        model.state = .playing
        model.updateSessionRecord(snapshot: frame)
        model.sessionRecorder?.noteRender(.delay, at: 31, milliseconds: 81, rate: 48000)
        model.markPlaybackGap(for: UUID())
        model.state = .paused
        model.markPlaybackGap(for: id)
        XCTAssertEqual(model.sessionRecorder?.record.diagnostics?.marks, 0)
        model.state = .playing
        model.markPlaybackGap(for: id)
        XCTAssertEqual(model.sessionHistory.records.first?.diagnostics?.marks, 1)
        model.shutdown()
        let saved = try XCTUnwrap(SessionHistoryStore(directory: store.directory).load().records.first)
        let log = try XCTUnwrap(saved.diagnostics)
        XCTAssertEqual(log.detected, 1)
        XCTAssertEqual(log.marks, 1)
        XCTAssertEqual(log.recent.last?.kind, .listener)
        for language in ["en", "ko", "ja"] {
            model.language = language
            let summary = model.sessionSummary(saved)
            XCTAssertTrue(summary.contains("00:00:34.250"))
            XCTAssertTrue(summary.contains("81.0 ms · 48 kHz"))
            XCTAssertTrue(summary.contains(model.t("Listener mark")))
            XCTAssertFalse(model.sessionSummary(saved, includeDiagnostics: false).contains("48 kHz"))
        }
    }
}
