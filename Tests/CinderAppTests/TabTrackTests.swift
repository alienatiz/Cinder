import XCTest
@testable import CinderApp

final class TabTrackTests: XCTestCase {
    private let track = TabTrack(frames: [
        0: CGRect(x: 0, y: 0, width: 100, height: 36),
        1: CGRect(x: 100, y: 0, width: 92, height: 36),
        2: CGRect(x: 192, y: 0, width: 92, height: 36),
        3: CGRect(x: 284, y: 0, width: 92, height: 36)
    ])

    func testReleaseUsesMeasuredTabBoundsAndCancelsOutside() {
        XCTAssertEqual(track.target(at: CGPoint(x: 99, y: 8)), 0)
        XCTAssertEqual(track.target(at: CGPoint(x: 100, y: 8)), 1)
        XCTAssertEqual(track.target(at: CGPoint(x: 240, y: 30)), 2)
        XCTAssertEqual(track.target(at: CGPoint(x: 375, y: 18)), 3)
        for point in [CGPoint(x: -1, y: 18), CGPoint(x: 376, y: 18),
                      CGPoint(x: 150, y: -1), CGPoint(x: 150, y: 36)] {
            XCTAssertNil(track.target(at: point))
        }
    }

    func testMovingIndicatorStaysInsideBarAndSettlesOnItsTab() {
        XCTAssertEqual(track.indicator(for: 0, following: 2)?.minX, 0)
        XCTAssertEqual(track.indicator(for: 1, following: 165)?.midX, 165)
        XCTAssertEqual(track.indicator(for: 3, following: 370)?.maxX, 376)
        XCTAssertEqual(track.indicator(for: 1, following: nil), track.frames[1])
        XCTAssertNil(TabTrack(frames: [:]).indicator(for: 0, following: nil))
    }
}
