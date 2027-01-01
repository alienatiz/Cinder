import Foundation
import CinderCore

extension AppModel {
    func durationIssue(minutes: Int) -> String? {
        do {
            let hours = try PlaybackDuration.hours(fromMinutes: minutes)
            var settings = self.settings
            settings.hours = hours
            var plan = settings.selectedPlan; plan.mode = .custom; settings.playbackPlan = plan
            try settings.validatePlayback()
            return nil
        } catch { return t(error.localizedDescription) }
    }

    func sessionDate(_ date: Date, time: Date.FormatStyle.TimeStyle = .shortened) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: time).locale(Locale(identifier: language)))
    }

    var goalTiming: PlaybackTiming? {
        guard goalSelected, let profile = activeEarphone else { return nil }
        let program = settings.selectedProgram
        // Checkpoints already credit this run. Freeze the endpoint once playback starts.
        let signal = sessionRecorder?.record.goalDuration.map {
            PlaybackTiming.signalTime(elapsed: $0, program: program)
        } ?? (profile.targetSeconds - profile.signalSeconds)
        return PlaybackTiming(remainingSignal: signal, program: program)
    }

    var runSettings: SessionSettings {
        guard let timing = goalTiming else { return settings }
        // Keep the normal whole-minute preset schema. The engine and history
        // use the exact stop time independently of this preparation envelope.
        var run = settings
        run.playbackPlan = nil
        let minimum = run.selectedProgram == .fullCycle ? 60.0 : 1.0
        run.hours = min(Double(PlaybackDuration.maximumMinutes), max(minimum, ceil(timing.sessionSeconds / 60))) / 60
        return run
    }

    func selectGoal() {
        guard !isLocked, activeEarphone != nil else { return }
        goalSelected = true
        resetProgressForConfiguration()
    }

    var plannedTiming: PlaybackTiming? {
        if goalSelected { return goalTiming }
        return try? PlaybackTiming(plan: settings.selectedPlan, customMinutes: settings.customDurationMinutes, program: settings.selectedProgram)
    }
    func estimatedPlanEnd(at now: Date) -> Date? {
        guard state == .playing || planRun?.nextStart != nil else { return nil }
        guard let run = planRun else { return now.addingTimeInterval(remaining) }
        let futureRests = max(0, run.sessions.count - run.completedSessions - 1)
        let minutes = run.totalMinutes - run.completedMinutes + futureRests * run.restMinutes
        if let next = run.nextStart {
            return max(now, next).addingTimeInterval(Double(minutes * 60))
        }
        return now.addingTimeInterval(remaining + Double((minutes - run.currentMinutes) * 60))
    }
    func selectPlanMode(_ mode: PlaybackPlan.Mode) {
        guard !isLocked else { return }
        goalSelected = false
        var plan = settings.selectedPlan; plan.mode = mode
        settings.playbackPlan = plan
        resetProgressForConfiguration(); savePlanPreference()
    }
    func applySplitPlan(sessionMinutes: Int, restMinutes: Int) {
        guard !isLocked else { return }
        let plan = PlaybackPlan(mode: .split40, sessionMinutes: sessionMinutes, restMinutes: restMinutes)
        do { try plan.validate() } catch { self.error = t(error.localizedDescription); return }
        goalSelected = false
        settings.playbackPlan = plan
        resetProgressForConfiguration(); savePlanPreference()
    }
    func savePlanPreference() {
        if let sessionSettingsIssue { error = sessionSettingsIssue; return }
        do { try storage.savePlaybackPlan(settings.selectedPlan, customHours: settings.hours) }
        catch { self.error = t(error.localizedDescription) }
    }
    var planSummary: String {
        if goalSelected { return Cycle.time(ceil(sessionDurationSeconds)) }
        switch settings.selectedPlan.mode {
        case .continuous40: return t("One 40-hour session")
        case .custom: return Cycle.time(settings.durationSeconds)
        case .split40:
            return String(format: t("Session count %d"), settings.plannedSessions.count)
        }
    }
    var planDetail: String {
        guard !goalSelected, settings.selectedPlan.mode == .split40 else { return planSummary }
        let runs = settings.plannedSessions
        return String(format: t("%d sessions, last one %@"), runs.count, Cycle.time(Double((runs.last ?? 0) * 60)))
    }
    var completedSessions: String {
        guard let run = planRun else { return "" }
        return String(format: t("%d of %d sessions completed"), run.completedSessions, run.sessions.count)
    }
    var planProgress: String? {
        guard let run = planRun else { return nil }
        switch run.phase {
        case .resting(let until):
            return t("Next session") + " " + sessionDate(until)
        case .completed: return t("Plan completed")
        case .cancelled: return t("Plan cancelled")
        case .playing: return completedSessions
        }
    }
}
