import Foundation

/// The next boundary in the current session. A split or truncated session
/// takes precedence over a cycle change at the very same frame.
public struct UpcomingStage: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case step(Int), betweenSessions, nextSession, finish
    }
    public let event: Event
    public let seconds: Int
    public let restIn: Int?

    public init?(program: PlaybackProgram, elapsed: Double, duration: Double, run: PlaybackPlanRun?) {
        guard elapsed.isFinite, duration.isFinite, elapsed >= 0, elapsed < duration,
              duration <= Double(PlaybackDuration.maximumMinutes * 72) else { return nil }
        let remaining = duration - elapsed
        var terminal: Event = .finish
        if let run, run.phase == .playing, run.completedSessions + 1 < run.sessions.count {
            terminal = run.restMinutes == 0 ? .nextSession : .betweenSessions
        }
        var candidate = terminal
        var delay = remaining
        var rest: Double? = terminal == .betweenSessions ? remaining : nil
        if program == .fullCycle {
            let step = Cycle.step(at: elapsed)
            let withinCycle = elapsed.truncatingRemainder(dividingBy: 3600)
            var boundary = Double(Cycle.seconds[...step].reduce(0, +)) - withinCycle
            if boundary < remaining {
                let next = (step + 1) % Cycle.seconds.count
                candidate = .step(next)
                delay = boundary
                if step != 1 && step != 5 {
                    var index = next
                    while index != 1 && index != 5 {
                        boundary += Double(Cycle.seconds[index])
                        index = (index + 1) % Cycle.seconds.count
                    }
                    if boundary < remaining { rest = boundary }
                }
            }
        }
        event = candidate
        seconds = Int(ceil(delay))
        // The main countdown already names the rest when it comes next.
        restIn = rest.flatMap { $0 > delay ? Int(ceil($0)) : nil }
    }
}
