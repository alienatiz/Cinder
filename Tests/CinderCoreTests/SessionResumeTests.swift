import XCTest
import CinderCore
import CinderDSP

final class SessionResumeTests: XCTestCase {
    func testSeekRestAndLastFramesAcrossSampleRates() throws {
        for rate in [32000, 44100, 48000, 192000] {
            let kernel = try XCTUnwrap(cinder_create(Double(rate), 2, -30))
            defer { cinder_destroy(kernel) }
            for offset in [Double.nan, .infinity, -1, 7200] { XCTAssertEqual(cinder_seek(kernel, offset), 0) }
            XCTAssertEqual(cinder_seek(kernel, 4501.5), 1)
            var l = [Float](repeating: 1, count: 1021), r = l
            cinder_render(kernel, &l, &r, 1021)
            XCTAssertEqual(l, [Float](repeating: 0, count: 1021))
            let values = cinder_metrics(kernel)
            XCTAssertEqual(values.frames, UInt64(4501.5 * Double(rate)) + 1021)
            XCTAssertEqual(values.sound_frames, UInt64(3900 * rate))
            XCTAssertEqual(cinder_seek(kernel, 1), 0)

            let single = try XCTUnwrap(cinder_create_for_program(Double(rate), 1.0 / 60, -30, 0))
            defer { cinder_destroy(single) }
            XCTAssertEqual(cinder_seek(single, 60 - 512 / Double(rate)), 1)
            cinder_render(single, &l, &r, 1021)
            XCTAssertEqual(cinder_metrics(single).finished, 1)
            XCTAssertEqual(cinder_metrics(single).sound_frames, UInt64(60 * rate))
            XCTAssertTrue(l[512...].allSatisfy { $0 == 0 })
        }
    }

    func testSplitContinuationCreditsOnlyNewFramesAcrossRestarts() throws {
        let now = Date()
        var settings = SessionSettings()
        settings.playbackPlan = PlaybackPlan(mode: .split40, sessionMinutes: 60, restMinutes: 30)
        let profile = EarphoneProfile(name: "A", targetMinutes: 120, settings: settings)
        var history = SessionHistory()
        history.earphones = EarphoneLibrary()
        try history.earphones?.save(profile)
        var record = SessionRecord(startedAt: now, outputName: "Old", settings: settings, earphone: profile)
        record.completedSessions = 1
        record.elapsedSeconds = 3600 + 1000
        record.signalSeconds = 3900
        record.endedAt = now
        record.outcome = .deviceChanged
        history.upsert(record)
        let resume = try XCTUnwrap(SessionResume(record, now: now))
        XCTAssertEqual(resume.offset, 1000)
        XCTAssertEqual(resume.remainingSeconds, 144000 - 4600)
        XCTAssertEqual(resume.run.completedMinutes, 60)
        XCTAssertNil(resume.run.nextStart)
        var recorder = SessionRecorder(resuming: resume, outputName: "USB", now: now, uptime: 0)
        var sample = resume.snapshot
        XCTAssertEqual(sample.sound, 900)
        sample.elapsed = 1300
        sample.sound = 1000
        recorder.update(snapshot: sample, phase: .playing, gain: -48, now: now, uptime: 300)
        recorder.finish(.appQuit, at: now)
        history.upsert(recorder.record)
        XCTAssertEqual(history.records.count, 1)
        XCTAssertEqual(recorder.record.previousOutcome, .deviceChanged)
        XCTAssertEqual(recorder.record.previousOutput, "Old")
        XCTAssertEqual(history.earphones?.selected?.signalSeconds, 4000)
        let next = try XCTUnwrap(SessionResume(recorder.record, now: now))
        XCTAssertEqual(next.offset, 1300)
        XCTAssertEqual(next.run.completedSessions, 1)
        try history.validate()
    }

    func testRestDeadlineAndInvalidCheckpoints() throws {
        let now = Date()
        var settings = SessionSettings()
        settings.playbackPlan = PlaybackPlan(mode: .split40, sessionMinutes: 60, restMinutes: 30)
        var rec = SessionRecorder(settings: settings, outputName: "DAC", now: now, uptime: 0)
        var s = AudioSnapshot()
        s.elapsed = 3600
        s.sound = 3000
        rec.update(snapshot: s, phase: .playing, gain: -30, now: now, uptime: 3600)
        rec.completeSession()
        rec.update(snapshot: AudioSnapshot(), phase: .resting, gain: -30, now: now, uptime: 3600,
                   restUntil: now.addingTimeInterval(1800))
        XCTAssertNil(SessionResume(rec.record, now: now))
        rec.finish(.stopped, at: now)
        XCTAssertEqual(SessionResume(rec.record, now: now.addingTimeInterval(400))?.run.nextStart, now.addingTimeInterval(1800))
        XCTAssertNil(SessionResume(rec.record, now: now.addingTimeInterval(1801))?.run.nextStart)
        var invalid = rec.record
        invalid.elapsedSeconds = 15000
        XCTAssertNil(SessionResume(invalid, now: now))
        invalid.elapsedSeconds = 3600
        invalid.outcome = .completed
        XCTAssertNil(SessionResume(invalid, now: now))
    }
}
