import XCTest
import CinderCore

final class UpcomingStageTests: XCTestCase {
    func testCycleTransitionsAndRestCountdown() throws {
        let cases: [(Double, Int, Int, Int?)] = [
            (0, 1, 900, nil), (899.9, 1, 1, nil), (900, 2, 300, nil),
            (1200, 3, 900, 2100), (2100, 4, 900, 1200), (3000, 5, 300, nil),
            (3300, 0, 300, nil), (3599.8, 0, 1, nil), (3600, 1, 900, nil)
        ]
        for (elapsed, index, seconds, rest) in cases {
            let stage = try XCTUnwrap(UpcomingStage(program: .fullCycle, elapsed: elapsed, duration: 7200, run: nil))
            XCTAssertEqual(stage.event, .step(index))
            XCTAssertEqual(stage.seconds, seconds)
            XCTAssertEqual(stage.restIn, rest)
        }
    }

    func testEndTakesPrecedenceAndSingleProgramsHaveNoCycle() {
        for program in PlaybackProgram.allCases {
            let last = UpcomingStage(program: program, elapsed: 3550.2, duration: 3600, run: nil)
            XCTAssertEqual(last?.event, .finish)
            XCTAssertEqual(last?.seconds, 50)
            XCTAssertNil(UpcomingStage(program: program, elapsed: 3600, duration: 3600, run: nil))
        }
        XCTAssertEqual(UpcomingStage(program: .pink, elapsed: 0, duration: 7200, run: nil)?.event, .finish)
        XCTAssertEqual(UpcomingStage(program: .fullCycle, elapsed: 3900, duration: 3960, run: nil)?.event, .finish)
    }

    func testSplitAndFinalSession() throws {
        for minutes in [0, 30] {
            var run = try PlaybackPlanRun(plan: PlaybackPlan(mode: .split40, sessionMinutes: 1200, restMinutes: minutes),
                                          customMinutes: 60, program: .pink)
            let next = UpcomingStage(program: .pink, elapsed: 71999, duration: 72000, run: run)
            XCTAssertEqual(next?.event, minutes == 0 ? .nextSession : .betweenSessions)
            let now = Date()
            run.finishSession(at: now)
            XCTAssertTrue(run.startNextSession(at: now.addingTimeInterval(Double(minutes * 60))))
            XCTAssertEqual(UpcomingStage(program: .pink, elapsed: 1, duration: 72000, run: run)?.event, .finish)
        }
    }
}
