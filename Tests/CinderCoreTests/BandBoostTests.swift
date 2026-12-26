import XCTest
import CinderCore
import CinderDSP

final class BandBoostTests: XCTestCase {
    private func samples(_ kernel: OpaquePointer, _ count: Int) -> ([Float], [Float]) {
        var left = [Float](repeating: 0, count: count), right = left
        cinder_render(kernel, &left, &right, UInt32(count))
        return (left, right)
    }

    private func tone(_ hz: Int32, rate: Int) -> [Float] {
        (0..<(rate / 10)).map { index in
            Float(0.1 * sin(2 * Double.pi * Double(hz) * Double(index) / Double(rate)))
        }
    }

    private func power(_ samples: [Float]) -> Double {
        samples.reduce(0.0) { $0 + Double($1) * Double($1) }
    }

    func testGainAtEachCenterAndRejectionOutsideTheBand() throws {
        for rate in [32000, 44100, 48000, 192000] {
            for band in BandBoost.Band.allCases where band != .off {
                let k = try XCTUnwrap(cinder_create_for_program(Double(rate), 1, 0, PlaybackProgram.music.step))
                defer { cinder_destroy(k) }
                let left = tone(band.rawValue, rate: rate)
                let right = tone(band == .bass ? 8000 : 100, rate: rate)
                XCTAssertEqual(cinder_music(k, left, right, UInt32(left.count)), 1)
                _ = samples(k, rate)
                _ = cinder_metrics(k)
                for db in [1, 3, 6] {
                    XCTAssertEqual(cinder_boost(k, band.rawValue, Int32(db)), 1)
                    _ = samples(k, rate / 10)
                    let (boosted, distant) = samples(k, rate / 10)
                    XCTAssertEqual(10 * log10(power(boosted) / power(left)), Double(db), accuracy: 0.01)
                    XCTAssertEqual(10 * log10(power(distant) / power(right)), 0, accuracy: 0.15)
                    let meter = cinder_metrics(k)
                    XCTAssertEqual(Double(meter.rms), sqrt((power(boosted) + power(distant)) / Double(2 * left.count)), accuracy: 0.00001)
                }
            }
        }
    }

    func testSwitchingAndBypassPreserveTheStreamAndStereoIsolation() throws {
        let k = try XCTUnwrap(cinder_create_for_program(48000, 1, 0, PlaybackProgram.music.step))
        defer { cinder_destroy(k) }
        let input = tone(100, rate: 48000)
        let silent = [Float](repeating: 0, count: input.count)
        XCTAssertEqual(cinder_music(k, input, silent, UInt32(input.count)), 1)
        _ = samples(k, 48000)
        var previous: Float = input.last!
        for hz: Int32 in [100, 8000, 1000, 100, 0] {
            XCTAssertEqual(cinder_boost(k, hz, hz == 0 ? 0 : 6), 1)
            let (left, right) = samples(k, input.count)
            let jumps = zip([previous] + left, left).map { abs($0 - $1) }
            XCTAssertLessThan(jumps.max()!, 0.004)
            XCTAssertEqual(right, silent)
            XCTAssertGreaterThan(power(left), 0.9 * power(input))
            previous = left.last!
        }
        XCTAssertEqual(cinder_boost(k, 100, 7), 0)
        XCTAssertEqual(cinder_boost(k, 999, 3), 0)
        XCTAssertEqual(cinder_boost(k, 0, 3), 0)
        XCTAssertEqual(samples(k, input.count).0, input)
        XCTAssertEqual(cinder_metrics(k).frames, 48000 + 6 * 4800)
    }

    func testBoostAtNoiseLoopBoundaryIsIndependentOfBlockSize() throws {
        let rate = 48000
        for step: Int32 in [0, 2] {
            let k = try XCTUnwrap(cinder_create_for_program(Double(rate), 1, 0, step))
            let reference = try XCTUnwrap(cinder_create_for_program(Double(rate), 1, 0, step))
            defer { cinder_destroy(k); cinder_destroy(reference) }
            for kernel in [k, reference] {
                XCTAssertEqual(cinder_boost(kernel, 100, 6), 1)
                _ = samples(kernel, 12 * rate - 240)
                XCTAssertEqual(cinder_boost(kernel, 8000, 3), 1)
            }
            let block = samples(k, 4096).0
            var pieces = [Float]()
            for count in [127, 113, 512, 1024, 2320] {
                pieces += samples(reference, count).0
            }
            XCTAssertEqual(block, pieces)
            let seamPower = power(Array(block.prefix(480))) / 480
            XCTAssertGreaterThan(seamPower, 0.25 * power(block) / Double(block.count))
            XCTAssertEqual(cinder_metrics(k).sound_frames, UInt64(12 * rate - 240 + block.count))
        }
    }

    func testRapidAutomationAndFullScaleInputStayBounded() throws {
        let k = try XCTUnwrap(cinder_create_for_program(48000, 1, 0, PlaybackProgram.music.step))
        defer { cinder_destroy(k) }
        let square: [Float] = (0..<480).map { $0 < 240 ? 0.5 : -0.5 }
        XCTAssertEqual(cinder_music(k, square, square, 480), 1)
        XCTAssertEqual(cinder_boost(k, 100, 6), 1)
        let (signal, _) = samples(k, 48000)
        XCTAssertGreaterThan(signal.max()!, 0.98)
        XCTAssertTrue(signal.allSatisfy { $0.isFinite && abs($0) <= 1 })
        for index in 0..<200 {
            let hz: Int32 = [100, 1000, 8000, 0][index % 4]
            XCTAssertEqual(cinder_boost(k, hz, hz == 0 ? 0 : 6), 1)
            let (left, right) = samples(k, 127)
            XCTAssertTrue(left.allSatisfy { $0.isFinite && abs($0) <= 1 })
            XCTAssertEqual(left, right)
        }
        cinder_pause(k, 1)
        _ = samples(k, 48000)
        let paused = cinder_metrics(k)
        XCTAssertEqual(paused.paused, 1)
        XCTAssertEqual(cinder_boost(k, 1000, 3), 1)
        XCTAssertTrue(samples(k, 1024).0.allSatisfy { $0 == 0 })
        XCTAssertEqual(cinder_metrics(k).frames, paused.frames)
        cinder_pause(k, 0)
        XCTAssertGreaterThan(power(samples(k, 1024).0), 0)
        cinder_stop(k)
        _ = samples(k, 48000)
        XCTAssertEqual(cinder_metrics(k).finished, 1)
    }
}
