import XCTest
import CinderDSP
@testable import CinderAudio

final class SignalLevelTests: XCTestCase {
    func testGeneratedSignalsShareADigitalReference() throws {
        for rate in [32000, 44100, 48000, 96000, 192000, 352800, 384000] {
            for step: Int32 in [0, 2, 3, 4] {
                let k = try XCTUnwrap(cinder_create_for_program(Double(rate), 1, -30, step))
                defer { cinder_destroy(k) }
                var a = [Float](repeating: 0, count: rate), b = a
                cinder_render(k, &a, &b, UInt32(rate))
                cinder_render(k, &a, &b, UInt32(rate))
                let rms = sqrt(a.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(rate))
                XCTAssertEqual(20 * log10(rms), -53.1, accuracy: 0.45)
            }
        }
    }

    func testMusicTrimOnlyAttenuatesAndPreservesBalanceAndPreviousTrack() throws {
        let l = try PreparedSamples(capacity: 2), r = try PreparedSamples(capacity: 2)
        l.append(0.001); r.append(-0.002)
        try MusicLoader.matchLevel(l, r)
        l.append(0.4); r.append(-0.2)
        try MusicLoader.matchLevel(l, r, from: 1)
        XCTAssertEqual(l[0], 0.001)
        XCTAssertEqual(r[0], -0.002)
        XCTAssertEqual(l[1], -2 * r[1])
        XCTAssertEqual(sqrt(Double(l[1]*l[1] + r[1]*r[1]) / 2), CINDER_SIGNAL_RMS, accuracy: 1e-6)
    }

    func testAdjacentStagesBlendWithoutAFadeToSilence() throws {
        for boundary in [2100.0, 3000.0] {
            let k = try XCTUnwrap(cinder_create(48000, 1, 0))
            defer { cinder_destroy(k) }
            XCTAssertEqual(cinder_seek(k, boundary - 1), 1)
            var a = [Float](repeating: 0, count: 480), b = a
            for block in 0...110 {
                let peak = cinder_render(k, &a, &b, 480)
                if block >= 95 {
                    XCTAssertGreaterThan(peak, 0.05)
                    XCTAssertLessThanOrEqual(peak, 0.5)
                }
            }
        }
    }
}
