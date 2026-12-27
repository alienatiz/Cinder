import XCTest
import CinderDSP

final class GainLimitTests: XCTestCase {
    func testRendererReservesBoostHeadroomEvenWithHigherControlRequests() throws {
        let k = try XCTUnwrap(cinder_create_for_program(48000, 1, 0, 3))
        defer { cinder_destroy(k) }
        for invalid in [Double.nan, -61, 1] { XCTAssertEqual(cinder_gain_limit(k, invalid), 0) }
        XCTAssertEqual(cinder_gain_limit(k, -40), 1)
        let wave = (0..<480).map { Float(0.25 * sin(2 * Double.pi * Double($0) / 48)) }
        XCTAssertEqual(cinder_music(k, wave, wave, 480), 1)
        var a = [Float](repeating: 0, count: 48000), b = a
        cinder_render(k, &a, &b, 48000)
        XCTAssertEqual(cinder_gain_limit(k, 0), 0)
        for db: Int32 in [6, 2, 0] {
            cinder_gain(k, 0)
            XCTAssertEqual(cinder_boost(k, db == 0 ? 0 : 1000, db), 1)
            let peak = cinder_render(k, &a, &b, 48000)
            XCTAssertEqual(peak, 0.0025, accuracy: 0.00001)
        }
    }
}
