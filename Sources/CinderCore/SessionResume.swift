import Foundation

/// A proposed continuation, never an automatic restoration of a schedule.
public struct SessionResume: Sendable {
    public let record: SessionRecord
    public let run: PlaybackPlanRun
    public let offset: Double
    public let remainingSeconds: Double

    public init?(_ record: SessionRecord, now: Date) {
        guard record.outcome != .active, record.outcome != .completed, record.elapsedSeconds > 0,
              record.detachedGoalDuration == nil,
              (try? record.validate()) != nil, (try? record.settings.validatePlayback()) != nil else { return nil }
        let sessions = record.settings.plannedSessions
        var completed = record.completedSessions
        guard sessions.indices.contains(completed) else { return nil }
        var start = Double(sessions.prefix(completed).reduce(0, +) * 60)
        let end = record.goalDuration ?? start + Double(sessions[completed] * 60)
        guard record.elapsedSeconds >= start, record.elapsedSeconds <= end else { return nil }
        // A quit between the last callback and completion bookkeeping may
        // have consumed the very last frame of this session.
        if record.elapsedSeconds == end {
            completed += 1
            start = end
            guard sessions.indices.contains(completed) else { return nil }
        }
        let offset = record.elapsedSeconds - start
        let rest = Double(record.settings.selectedPlan.restMinutes * 60)
        var until: Date?
        if completed > 0, offset == 0, rest > 0 {
            let legacyRest = completed > record.completedSessions ? rest :
                (record.previousOutcome == nil ? max(0, rest * Double(completed) - record.betweenRestSeconds) : 0)
            let deadline = record.restUntil ?? record.updatedAt.addingTimeInterval(legacyRest)
            if deadline > now { until = min(deadline, now.addingTimeInterval(rest)) }
        }
        guard let run = try? PlaybackPlanRun(resuming: record.settings, completed: completed, restUntil: until) else { return nil }
        self.record = record
        self.run = run
        self.offset = offset
        remainingSeconds = (record.goalDuration ?? Double(run.totalMinutes * 60)) - record.elapsedSeconds
    }

    public var snapshot: AudioSnapshot {
        var sample = AudioSnapshot()
        sample.elapsed = offset
        sample.sound = PlaybackTiming.signalTime(elapsed: offset, program: record.settings.selectedProgram)
        return sample
    }
}
