import XCTest
import CinderCore
@testable import CinderApp
@testable import CinderPlatform

final class TerminalScheduleTests: XCTestCase {
    private let dac = OutputDevice(id: 10, uid: "usb", name: "USB DAC", transport: 0)
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return value
    }

    private func preview(_ time: String, interval: Int = 0, count: Int = 1, minutes: Int = 540,
                         day: Int = 6, profile: EarphoneProfile? = nil) throws -> TerminalSchedule {
        let plan = try TerminalPlan(["--device", dac.name, "--minutes", String(minutes)])
        let preset = SchedulingPreset(name: "Night", time: time, repeatDays: interval, sessions: count)
        let now = calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: 20))!
        return try TerminalSchedule(plan: plan, preset: preset, devices: [dac], profile: profile,
                                    savedGain: -20, now: now, calendar: calendar)
    }

    func testLocalClockAndOverlapUseExistingScheduleRules() throws {
        let single = try preview("19:00")
        XCTAssertEqual(single.starts.count, 1)
        XCTAssertEqual(calendar.component(.day, from: single.starts[0]), 7)
        XCTAssertEqual(single.gain, -30)
        let daily = try preview("22:30", interval: 1, count: 4)
        XCTAssertEqual(daily.starts.map { calendar.component(.hour, from: $0) }, [22, 22, 22, 22])
        XCTAssertEqual(daily.starts[2].timeIntervalSince(daily.starts[1]), 23 * 3600)
        let long = try preview("22:30", interval: 1, count: 3, minutes: 40 * 60)
        XCTAssertEqual(long.starts.map { calendar.component(.day, from: $0) }, [6, 8, 10])
    }

    func testInvalidAndMissingLocalTimesAreRejected() {
        for time in ["24:00", "2:30", "11:60", "02:30", ""] {
            XCTAssertThrowsError(try preview(time, day: 7))
        }
        XCTAssertThrowsError(try preview("23:00", count: 2))
        XCTAssertThrowsError(try preview("23:00", interval: 366))
        XCTAssertThrowsError(try preview("23:00", interval: 1, count: 0))
        XCTAssertThrowsError(try preview("23:00", interval: 1, count: 366))
    }

    @MainActor func testPreviewPinsRouteAndProfileWithoutExposingACommand() throws {
        var profile = EarphoneProfile(name: "IEM", targetMinutes: 540, settings: SessionSettings())
        profile.maximumGainDB = -45
        let schedule = try preview("23:00", profile: profile)
        XCTAssertEqual(schedule.gain, -45)
        XCTAssertNoThrow(try schedule.validateRoute(devices: [dac], profile: profile))
        let replacement = OutputDevice(id: 11, uid: dac.uid, name: dac.name, transport: 0)
        XCTAssertThrowsError(try schedule.validateRoute(devices: [replacement], profile: profile))
        XCTAssertThrowsError(try schedule.validateRoute(devices: [dac], profile: nil))
        profile.maximumGainDB = -50
        XCTAssertThrowsError(try schedule.validateRoute(devices: [dac], profile: profile))
        XCTAssertThrowsError(try TerminalControl(["schedule"]))
        XCTAssertThrowsError(try CinderEntry.terminal(["schedule"]))
        XCTAssertFalse(CinderEntry.usage(interactive: false).contains("cinder schedule"))
    }
}
