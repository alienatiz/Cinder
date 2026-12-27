import XCTest
import CinderCore
import CinderDSP
@testable import CinderAudio

final class PlaybackDiagnosticsTests: XCTestCase {
    private func render(_ k: OpaquePointer, sample: Double, ms: UInt64, frames: UInt32 = 480, peak: Float? = nil) {
        var l = [Float](repeating: 0, count: Int(frames)), r = l
        let measured = cinder_render(k, &l, &r, frames)
        cinder_observe_render(k, sample, ms * 1_000_000, frames, peak ?? measured)
    }

    @MainActor func testVariableBlocksClockJumpsAndLateCallbacksAreDrainedOnce() throws {
        let kernel = try RenderKernel(rate: 48000, hours: 1, gain: -30, program: .pink)
        let k = kernel.pointer
        XCTAssertEqual(cinder_seek(k, 312), 1)
        render(k, sample: 0, ms: 1000, frames: 960)
        render(k, sample: 960, ms: 1020)
        render(k, sample: 1440, ms: 1079)
        render(k, sample: 1920, ms: 1139) // exactly 50 ms beyond nominal
        render(k, sample: 3360, ms: 1239) // late and forward 20 ms
        render(k, sample: 0, ms: 1249)
        render(k, sample: .nan, ms: 1259)
        render(k, sample: 810, ms: 1269)
        var recorder = SessionRecorder(settings: SessionSettings(), outputName: "Test", now: .now, uptime: 0)
        kernel.collectDiagnostics(into: &recorder, rate: 48000)
        kernel.collectDiagnostics(into: &recorder, rate: 48000)
        let log = try XCTUnwrap(recorder.record.diagnostics)
        XCTAssertEqual(log.detected, 3)
        XCTAssertEqual(log.recent.map(\.kind), [.delay, .timeline, .timeline])
        XCTAssertEqual(log.recent.map(\.milliseconds), [50, 20, -80])
        XCTAssertEqual(log.recent.first?.seconds, 312.04)
        XCTAssertEqual(log.recent.last?.sampleRate, 48000)
    }

    @MainActor func testHighRateGapIsRecordedAndRetainsItsClock() throws {
        for rate in [352800.0, 384000] {
            let kernel = try RenderKernel(rate: rate, hours: 1, gain: -30, program: .band)
            let frames = UInt32(rate / 100)
            render(kernel.pointer, sample: 0, ms: 1000, frames: frames)
            render(kernel.pointer, sample: rate / 50, ms: 1010, frames: frames)
            var recorder = SessionRecorder(settings: SessionSettings(), outputName: "USB", now: .now, uptime: 0)
            kernel.collectDiagnostics(into: &recorder, rate: rate)
            let gap = try XCTUnwrap(recorder.record.diagnostics?.recent.first)
            XCTAssertEqual(gap.sampleRate, rate)
            XCTAssertEqual(gap.milliseconds, 10)
        }
    }

    func testSilenceCountsOnceAndIgnoresMusicRestsAndPause() throws {
        var event = CinderRenderEvent()
        for offset in [0.0, 901, 1201, 2101, 3001, 3301] {
            let k = try XCTUnwrap(cinder_create(48000, 1, -30))
            defer { cinder_destroy(k) }
            XCTAssertEqual(cinder_seek(k, offset), 1)
            for i in 0..<13 {
                render(k, sample: Double(i * 480), ms: UInt64(i * 10), peak: 0)
            }
            if offset == 0 || offset == 1201 {
                XCTAssertEqual(cinder_next_event(k, &event), 1)
                XCTAssertEqual(event.kind, CINDER_ZERO)
                XCTAssertEqual(event.seconds, offset)
            }
            XCTAssertEqual(cinder_next_event(k, &event), 0)
            cinder_pause(k, 1)
            render(k, sample: 0, ms: 250)
            cinder_pause(k, 0)
            render(k, sample: 0, ms: 9000)
            XCTAssertEqual(cinder_next_event(k, &event), 0)
        }
    }

    func testBoundedQueueReportsDroppedEventsAndCanRefill() throws {
        let k = try XCTUnwrap(cinder_create_for_program(48000, 1, -30, 2))
        defer { cinder_destroy(k) }
        var event = CinderRenderEvent()
        for _ in 0..<2 {
            for i in 0...Int(CINDER_EVENT_CAPACITY) + 3 {
                render(k, sample: 0, ms: UInt64(i * 10))
            }
            XCTAssertEqual(cinder_take_overflow(k), 3)
            XCTAssertEqual(cinder_take_overflow(k), 0)
            for _ in 0..<CINDER_EVENT_CAPACITY {
                XCTAssertEqual(cinder_next_event(k, &event), 1)
                XCTAssertEqual(event.kind, CINDER_JUMP)
            }
            XCTAssertEqual(cinder_next_event(k, &event), 0)
            cinder_pause(k, 1)
            render(k, sample: 0, ms: 400)
            cinder_pause(k, 0)
        }
    }

    func testLegacyHistoryStartsMonitoringAtResumeAndRetainsBoundedLogAcrossSplits() throws {
        var settings = SessionSettings()
        settings.playbackPlan = PlaybackPlan(mode: .split40, sessionMinutes: 60, restMinutes: 15)
        var record = SessionRecord(startedAt: .now, outputName: "Test", settings: settings)
        record.elapsedSeconds = 3604
        record.completedSessions = 1
        record.signalSeconds = 3004
        record.outcome = .interrupted
        record.endedAt = .now
        let legacy = try JSONDecoder().decode(SessionRecord.self, from: JSONEncoder().encode(record))
        XCTAssertNil(legacy.diagnostics)
        var recorder = SessionRecorder(resuming: try XCTUnwrap(SessionResume(legacy, now: .now)),
                                       outputName: "USB", now: .now, uptime: 0)
        var s = AudioSnapshot()
        s.elapsed = 23
        recorder.update(snapshot: s, phase: .playing, gain: -30, now: .now, uptime: 1)
        for i in 4...20 { recorder.noteRender(.delay, at: Double(i), milliseconds: 99, rate: 44100) }
        recorder.noteRender(.delay, at: .nan, milliseconds: 99, rate: 44100)
        recorder.noteOverflow(3)
        recorder.markGap(rate: 48000)
        recorder.finish(.appQuit, at: .now)
        recorder.markGap()
        let saved = try JSONDecoder().decode(SessionRecord.self, from: JSONEncoder().encode(recorder.record))
        let next = SessionRecorder(resuming: try XCTUnwrap(SessionResume(saved, now: .now)),
                                   outputName: "USB", now: .now, uptime: 0)
        let log = try XCTUnwrap(next.record.diagnostics)
        XCTAssertEqual(log.startSeconds, 3604)
        XCTAssertEqual(log.recent.count, 8)
        XCTAssertEqual(log.recent.first?.seconds, 3614)
        XCTAssertEqual(log.recent.last?.seconds, 3623)
        XCTAssertEqual(log.recent.last?.sampleRate, 48000)
        XCTAssertEqual(log.recent.last?.stage, 0)
        XCTAssertEqual(log.detected, 17)
        XCTAssertEqual(log.marks, 1)
        XCTAssertEqual(log.overflow, 3)
        try next.record.validate()
    }
}
