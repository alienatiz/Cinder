import XCTest
import CinderCore
import CinderDSP
@testable import CinderAudio

final class OutputCheckTests: XCTestCase {
    func testStereoRoutingAndFiveSecondLimitForEveryCheck() throws {
        XCTAssertNil(cinder_create_check(48000, -30, 99))
        for rate in [32000, 44100, 48000, 192000] {
            for mode in OutputCheck.allCases {
                let kernel = try RenderKernel(checkRate: Double(rate), gain: -2, check: mode)
                let n = rate * 5, half = n / 2
                var l = [Float](repeating: 1, count: n + 41), r = l
                cinder_render(kernel.pointer, &l, &r, UInt32(l.count))
                let result = cinder_metrics(kernel.pointer)
                XCTAssertEqual(result.frames, UInt64(n))
                XCTAssertEqual(result.finished, 1)
                XCTAssertLessThanOrEqual(result.peak, 0.016)
                XCTAssertTrue(l.suffix(42).allSatisfy { $0 == 0 } && r.suffix(42).allSatisfy { $0 == 0 })
                if mode != .silence { XCTAssertGreaterThan(result.peak, 0) }
                switch mode {
                case .left: XCTAssertTrue(r.allSatisfy { $0 == 0 })
                case .right: XCTAssertTrue(l.allSatisfy { $0 == 0 })
                case .alternate:
                    XCTAssertEqual(Array(l[..<half]), Array(r[half..<n]))
                    XCTAssertTrue(r[..<half].allSatisfy { $0 == 0 } && l[half...].allSatisfy { $0 == 0 })
                    XCTAssertEqual(l[half - 1], 0)
                case .stereo: XCTAssertNotEqual(l, r)
                case .inverted: XCTAssertEqual(l, r.map { -$0 })
                case .silence: XCTAssertEqual(result.peak, 0)
                case .mono: XCTAssertEqual(l, r)
                case .sweep, .bass:
                    XCTAssertEqual(l, r)
                    func crossings(_ second: Int) -> Int {
                        let start = second * rate
                        return (start..<(start + rate - 1)).reduce(0) { $0 + (l[$1] < 0 && l[$1+1] >= 0 ? 1 : 0) }
                    }
                    XCTAssertGreaterThan(crossings(4), crossings(0))
                    XCTAssertTrue((mode == .bass ? 125...150 : 6400...6800).contains(crossings(4)))
                }
            }
        }
    }

    func testFiveSecondLimitAndGainCapAreIndependentOfPolling() throws {
        XCTAssertEqual(GainPolicy.outputCheck(-48), -48)
        XCTAssertEqual(GainPolicy.outputCheck(0), -30)
        XCTAssertThrowsError(try RenderKernel(checkRate: 48000, gain: .nan))
        XCTAssertNil(cinder_create_output_check(48000, -29))
        for rate in [32000, 44100, 48000, 192000] {
            let kernel = try RenderKernel(checkRate: Double(rate), gain: 0)
            let n = 5 * rate
            var left = [Float](repeating: 1, count: n + 97), right = left
            cinder_render(kernel.pointer, &left, &right, UInt32(n + 97))
            let sample = cinder_metrics(kernel.pointer)
            XCTAssertEqual(sample.finished, 1)
            XCTAssertEqual(Int(sample.frames), n)
            XCTAssertEqual(sample.frames, sample.sound_frames)
            XCTAssertGreaterThan(sample.peak, 0)
            XCTAssertLessThanOrEqual(sample.peak, 0.016)
            XCTAssertEqual(left[0], 0)
            XCTAssertTrue(left.suffix(98).allSatisfy { $0 == 0 })
            XCTAssertEqual(left, right)
        }
    }
}
