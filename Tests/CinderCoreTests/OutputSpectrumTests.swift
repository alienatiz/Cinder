import XCTest
import CinderDSP
import CinderCore
@testable import CinderAudio

final class OutputSpectrumTests: XCTestCase {
    func testSignalLevelStereoPhaseBoostAndPause() throws {
        for rate in [32000, 44100, 48000, 192000, 352800, 384000] {
            for band in [BandBoost.Band.bass, .mids, .treble] {
                let k = try XCTUnwrap(cinder_create_for_program(Double(rate), 1, -10, 3))
                defer { cinder_destroy(k) }
                let analyzer = try XCTUnwrap(OutputSpectrum(rate: Double(rate)))
                let hz = Double(band.rawValue)
                let tone = (0..<(rate / 10)).map { Float(0.1 * sin(2 * .pi * hz * Double($0) / Double(rate))) }
                XCTAssertEqual(cinder_music(k, tone, tone.map { -$0 }, UInt32(tone.count)), 1)
                var l = [Float](repeating: 0, count: rate), r = l
                cinder_render(k, &l, &r, UInt32(rate))
                XCTAssertNil(analyzer.read(k))
                cinder_render(k, &l, &r, 127)
                XCTAssertNil(analyzer.read(k))
                cinder_render(k, &l, &r, UInt32(rate / 10))
                let levels = try XCTUnwrap(analyzer.read(k))
                let index = try XCTUnwrap(OutputSpectrum.centers.firstIndex(of: Int(band.rawValue)))
                XCTAssertEqual(levels.count, OutputSpectrum.centers.count)
                XCTAssertEqual(levels.max(), levels[index])
                XCTAssertEqual(levels[index], -33, accuracy: 2.5)
                XCTAssertTrue(levels.allSatisfy { (-90...0).contains($0) })
                XCTAssertEqual(cinder_boost(k, band.rawValue, 6), 1)
                cinder_render(k, &l, &r, UInt32(rate / 5))
                _ = analyzer.read(k)
                cinder_render(k, &l, &r, UInt32(rate / 10))
                let boosted = try XCTUnwrap(analyzer.read(k))
                XCTAssertEqual(boosted[index] - levels[index], 6, accuracy: 0.2)
                cinder_pause(k, 1)
                cinder_render(k, &l, &r, UInt32(rate))
                _ = analyzer.read(k)
                cinder_render(k, &l, &r, UInt32(rate / 10))
                XCTAssertEqual(analyzer.read(k)?.max(), -90)
            }
        }
    }

    func testPollingDoesNotChangeAudioOrConsumeMetrics() throws {
        let active = try XCTUnwrap(cinder_create_for_program(48000, 1, -30, 0))
        let reference = try XCTUnwrap(cinder_create_for_program(48000, 1, -30, 0))
        defer { cinder_destroy(active); cinder_destroy(reference) }
        let analyzer = try XCTUnwrap(OutputSpectrum(rate: 48000))
        for n in [127, 4096, 257, 1021, 8192, 12000] {
            var left = [Float](repeating: 0, count: n), right = left, a = left, b = left
            _ = analyzer.read(active)
            cinder_render(active, &left, &right, UInt32(n))
            cinder_render(reference, &a, &b, UInt32(n))
            XCTAssertEqual(left, a)
            XCTAssertEqual(right, b)
        }
        let a = cinder_metrics(active), b = cinder_metrics(reference)
        XCTAssertEqual(a.peak, b.peak)
        XCTAssertEqual(a.rms, b.rms)
        XCTAssertEqual(a.frames, b.frames)
        XCTAssertEqual(a.sound_frames, b.sound_frames)
        let reopened = try XCTUnwrap(OutputSpectrum(rate: 48000))
        XCTAssertNil(reopened.read(active))
        XCTAssertNil(OutputSpectrum(rate: .nan))
    }
}
