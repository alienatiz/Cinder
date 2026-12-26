import XCTest
import CinderCore
import CinderDSP
@testable import CinderAudio

final class OutputCheckTests: XCTestCase {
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
