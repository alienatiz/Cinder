import XCTest
import CinderDSP
import CinderCore
@testable import CinderAudio

final class EarphoneSequenceTests: XCTestCase {
    func testSequenceMatchesIndividualChecksAcrossCallbackBoundaries() throws {
        let steps = OutputCheck.earphoneChecks
        XCTAssertEqual(steps, [.alternate, .mono, .bass, .sweep, .inverted, .silence])
        XCTAssertThrowsError(try RenderKernel(checkRate: 48000, gain: 0, checks: []))
        XCTAssertThrowsError(try RenderKernel(checkRate: 48000, gain: 0, checks: OutputCheck.allCases))
        for rate in [44100, 48000, 192000] {
            let sequence = try RenderKernel(checkRate: Double(rate), gain: 0, checks: steps)
            let frames = 30 * rate
            var a = [Float](repeating: 1, count: frames + 37), b = a
            a.withUnsafeMutableBufferPointer { left in
                b.withUnsafeMutableBufferPointer { right in
                    for i in stride(from: 0, to: left.count, by: 1021) {
                        cinder_render(sequence.pointer, left.baseAddress! + i, right.baseAddress! + i,
                                      UInt32(min(1021, left.count - i)))
                    }
                }
            }
            let result = cinder_metrics(sequence.pointer)
            XCTAssertEqual(result.frames, UInt64(frames))
            XCTAssertEqual(result.finished, 1)
            XCTAssertLessThanOrEqual(result.peak, 0.016)
            for (i, step) in steps.enumerated() {
                let single = try RenderKernel(checkRate: Double(rate), gain: 0, check: step)
                var l = [Float](repeating: 0, count: 5 * rate), r = l
                cinder_render(single.pointer, &l, &r, UInt32(l.count))
                let range = (i * l.count)..<((i + 1) * l.count)
                XCTAssertEqual(Array(a[range]), l)
                XCTAssertEqual(Array(b[range]), r)
            }
            XCTAssertTrue(a.suffix(37).allSatisfy { $0 == 0 } && b.suffix(37).allSatisfy { $0 == 0 })
        }
    }
}
