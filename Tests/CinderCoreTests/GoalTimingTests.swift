import XCTest
import CinderCore
import CinderDSP

final class GoalTimingTests: XCTestCase {
    func testSignalTimeInverseStopsBeforeRestsAndIncludesOnlyNecessaryBreaks() throws {
        for (signal, duration) in [(0.25, 0.25), (900, 900), (901, 1201), (3000, 3300),
                                   (3000.25, 3600.25), (9600, 11400), (144000, 172500),
                                   (3600000, 4319700)] {
            let timing = try XCTUnwrap(PlaybackTiming(remainingSignal: signal, program: .fullCycle))
            XCTAssertEqual(timing.sessionSeconds, duration)
            XCTAssertEqual(PlaybackTiming.signalTime(elapsed: duration, program: .fullCycle), signal)
            XCTAssertEqual(PlaybackTiming(remainingSignal: signal, program: .pink)?.sessionSeconds, signal)
        }
        for invalid in [0, -1, Double.nan, .infinity, 3600001] {
            XCTAssertNil(PlaybackTiming(remainingSignal: invalid, program: .band))
        }
    }

    func testRendererStopsInsideABlockWithoutWaitingForTheUI() throws {
        let check = try XCTUnwrap(cinder_create_output_check(48000, -30))
        defer { cinder_destroy(check) }
        XCTAssertEqual(cinder_end_at(check, 60), 0)
        for rate in [44100, 48000, 192000, 352800, 384000] {
            for endpoint in [0.125, 1200.25, 3300, 4319700] {
                let k = try XCTUnwrap(cinder_create(Double(rate), 1, -30))
                defer { cinder_destroy(k) }
                XCTAssertEqual(cinder_end_at(k, .nan), 0)
                XCTAssertEqual(cinder_end_at(k, endpoint), 1)
                XCTAssertEqual(cinder_seek(k, endpoint - 128 / Double(rate)), 1)
                var a = [Float](repeating: 1, count: 512), b = a
                cinder_render(k, &a, &b, 512)
                let result = cinder_metrics(k)
                XCTAssertEqual(result.finished, 1)
                XCTAssertEqual(result.frames, UInt64(ceil(endpoint * Double(rate))))
                XCTAssertEqual(Double(result.sound_frames) / Double(rate),
                               PlaybackTiming.signalTime(elapsed: endpoint, program: .fullCycle),
                               accuracy: 1 / Double(rate))
                XCTAssertTrue(a[128...].allSatisfy { $0 == 0 })
                XCTAssertEqual(cinder_end_at(k, 1), 0)
            }
        }
    }
}
