import Foundation
import CinderCore
import CinderPlatform

/// Preview only. Resolving a schedule never arms a timer or starts playback.
struct TerminalSchedule {
    let starts: [Date]
    let output: TerminalOutput
    let profileID: UUID?
    let gain: Double
    let minutes: Int
    let program: PlaybackProgram

    init(plan: TerminalPlan, preset: SchedulingPreset, devices: [OutputDevice], profile: EarphoneProfile?,
         savedGain: Double, now: Date, calendar: Calendar) throws {
        let device = try plan.device(in: devices)
        output = TerminalOutput(id: device.id, uid: device.uid, name: device.name)
        try output.validate(in: devices)
        profileID = profile?.id
        try GainPolicy.validate(savedGain)
        let limit = profile?.maximumGainDB ?? GainPolicy.maximum
        try GainPolicy.validate(limit)
        gain = min(plan.gain ?? savedGain, limit, GainPolicy.initial)
        minutes = try PlaybackDuration.minutes(fromHours: plan.hours)
        program = plan.program

        let first = try preset.nextDate(after: now, calendar: calendar)
        // A nonexistent local time can be rounded forward by Calendar.nextDate.
        guard String(format: "%02d:%02d", calendar.component(.hour, from: first),
                     calendar.component(.minute, from: first)) == preset.time else {
            throw CinderError.audio("The selected time does not exist on this date.")
        }
        var dates = [first]
        var previous = first
        for _ in 1..<preset.sessions {
            let end = previous.addingTimeInterval(Double(minutes) * 60)
            let next = try ScheduleRules.next(anchor: first, days: preset.repeat_days, after: end, calendar: calendar)
            dates.append(next)
            previous = next
        }
        starts = dates
    }

    func validateRoute(devices: [OutputDevice], profile: EarphoneProfile?) throws {
        try output.validate(in: devices)
        guard profile?.id == profileID, gain <= (profile?.maximumGainDB ?? GainPolicy.maximum) else {
            throw CinderError.audio("Review the earphone profile and gain before scheduling.")
        }
    }
}
