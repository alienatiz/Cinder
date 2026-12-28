import XCTest
import CinderDSP

final class MusicRingTests: XCTestCase {
    func testStereoWrapAndStarvationDoNotReplayOrCountMissingFrames() throws {
        let k = try XCTUnwrap(cinder_create_for_program(48000, 1, 0, 3))
        defer { cinder_destroy(k) }
        XCTAssertEqual(cinder_seek(k, 5), 1)
        XCTAssertEqual(cinder_stream_init(k, 96001), 0)
        XCTAssertEqual(cinder_stream_init(k, 4096), 1)
        XCTAssertEqual(cinder_stream_init(k, 4096), 0)
        XCTAssertEqual(cinder_stream_offset(k), 240000)
        let a = [Float](repeating: 0.15, count: 4096)
        let b = [Float](repeating: -0.3, count: 4096)
        XCTAssertEqual(cinder_stream_write(k, a, b, 3584), 1)
        XCTAssertEqual(cinder_stream_space(k), 512)
        XCTAssertEqual(cinder_stream_write(k, b, a, 513), 0)
        var l = a, r = b
        cinder_render(k, &l, &r, 3072)
        XCTAssertEqual(cinder_stream_write(k, b, a, 3584), 1)
        XCTAssertEqual(cinder_stream_space(k), 0)
        cinder_render(k, &l, &r, 4096)
        XCTAssertGreaterThan(l[511], 0)
        XCTAssertLessThan(r[511], 0)
        XCTAssertLessThan(l[512], 0)
        XCTAssertGreaterThan(r[512], 0)
        XCTAssertLessThan(l[4095], 0)
        XCTAssertEqual(cinder_stream_underrun(k), 0)
        let before = cinder_metrics(k)
        XCTAssertEqual(cinder_render(k, &l, &r, 64), 0)
        XCTAssertEqual(cinder_stream_underrun(k), 1)
        XCTAssertEqual(cinder_metrics(k).frames, before.frames)
        XCTAssertEqual(cinder_metrics(k).sound_frames, before.sound_frames)
        XCTAssertEqual(cinder_metrics(k).finished, 1)
    }

    func testCycleOffsetCountsOnlyMusicAndItsCrossfade() throws {
        let rate = 384000.0
        for (offset, music) in [(0.0, 0.0), (2101, 1), (3000.025, 900.025), (5703, 903.05)] {
            let k = try XCTUnwrap(cinder_create(rate, 9, -30))
            defer { cinder_destroy(k) }
            XCTAssertEqual(cinder_seek(k, offset), 1)
            XCTAssertEqual(cinder_stream_offset(k), UInt64((music * rate).rounded()))
            XCTAssertEqual(cinder_stream_length(k), 9 * UInt64(900.05 * rate))
        }
    }
}
