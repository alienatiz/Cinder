import Foundation

public enum SessionOutcome: String, Codable, Sendable, CaseIterable {
    case active, completed, stopped, deviceChanged, failed, appQuit, interrupted, missedSchedule
    public var label: String {
        switch self {
        case .active: return "In progress"
        case .completed: return "Completed"
        case .stopped: return "Stopped by user"
        case .deviceChanged: return "Output changed or disconnected"
        case .failed: return "Playback failed"
        case .appQuit: return "App quit"
        case .interrupted: return "Interrupted before last close"
        case .missedSchedule: return "Scheduled start missed"
        }
    }
}

public enum SessionPhase: String, Codable, Sendable { case preparing, playing, paused, resting }

public struct SessionRecord: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let startedAt: Date
    public var updatedAt: Date
    public var endedAt: Date?
    public fileprivate(set) var outputName: String
    public fileprivate(set) var previousOutcome: SessionOutcome?
    public fileprivate(set) var previousOutput: String?
    public fileprivate(set) var restUntil: Date?
    public fileprivate(set) var diagnostics: PlaybackDiagnostics?
    public fileprivate(set) var earphoneID: UUID?
    public fileprivate(set) var earphoneName: String?
    private var hasRecordedSignal: Bool {
        guard endedAt != nil, outcome != .active, signalSeconds > 0 else { return false }
        // A missed restart can follow completed sessions in the same split plan.
        return outcome != .missedSchedule || (settings.selectedPlan.mode == .split40 && completedSessions > 0)
    }
    public var canLinkEarphones: Bool { earphoneID == nil && hasRecordedSignal }
    public var canUnlinkEarphones: Bool { earphoneID != nil && hasRecordedSignal }
    public let settings: SessionSettings
    /// Exact stop time of a profile-targeted run, including internal rests.
    public fileprivate(set) var goalDuration: Double?
    // A detached goal must not resume using the rounded preparation duration.
    fileprivate(set) var detachedGoalDuration: Double?
    public var outcome: SessionOutcome = .active
    public var completedSessions = 0
    public var elapsedSeconds: Double = 0
    public var signalSeconds: Double = 0
    public var betweenRestSeconds: Double = 0
    public var pausedSeconds: Double = 0
    public var preparingSeconds: Double = 0
    public var minimumGainDB: Double
    public var maximumGainDB: Double
    public var cycleRestSeconds: Double { max(0, elapsedSeconds - signalSeconds) }
    public var plannedSessions: Int { settings.plannedSessions.count }

    public init(id: UUID = UUID(), startedAt: Date, outputName: String, settings: SessionSettings, earphone: EarphoneProfile? = nil) {
        earphoneID = earphone?.id
        earphoneName = earphone?.name
        self.id = id; self.startedAt = startedAt; updatedAt = startedAt
        self.outputName = outputName; self.settings = settings
        minimumGainDB = settings.gainDB; maximumGainDB = settings.gainDB
    }
    public func validate() throws {
        try settings.validate()
        if let duration = goalDuration ?? detachedGoalDuration {
            let linked = goalDuration != nil && detachedGoalDuration == nil && earphoneID != nil
            let detached = goalDuration == nil && detachedGoalDuration != nil && canLinkEarphones
            guard linked || detached, settings.selectedPlan.mode == .custom, duration > 0,
                  duration <= Double(PlaybackDuration.maximumMinutes * 72) else {
                throw CinderError.audio("Invalid session record.")
            }
        }
        try GainPolicy.validate(minimumGainDB); try GainPolicy.validate(maximumGainDB)
        let times = [elapsedSeconds, signalSeconds, betweenRestSeconds, pausedSeconds, preparingSeconds]
        guard outputName.utf8.count <= 4096,
              diagnostics?.valid != false,
              (previousOutput?.utf8.count ?? 0) <= 4096,
              restUntil?.timeIntervalSince1970.isFinite != false,
              (earphoneID == nil) == (earphoneName == nil),
              earphoneName.map(EarphoneProfile.validName) ?? true,
              [startedAt, updatedAt, endedAt ?? updatedAt].allSatisfy({ $0.timeIntervalSince1970.isFinite }),
              times.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 1_000_000_000 }),
              signalSeconds <= elapsedSeconds, minimumGainDB <= maximumGainDB,
              (0...plannedSessions).contains(completedSessions),
              (outcome == .active) == (endedAt == nil) else {
            throw CinderError.audio("Invalid session record.")
        }
    }
}

/// Updated on the control actor, never from an audio render callback.
public struct SessionRecorder: Sendable {
    public private(set) var record: SessionRecord
    private let sessions: [Int]
    private var phase: SessionPhase = .preparing
    private var lastUptime: Double
    private var completedElapsed: Double = 0
    private var completedSignal: Double = 0
    private var currentElapsed: Double = 0
    private var currentSignal: Double = 0

    public init(settings: SessionSettings, outputName: String, now: Date, uptime: Double, earphone: EarphoneProfile? = nil,
                goalDuration: Double? = nil) {
        record = SessionRecord(startedAt: now, outputName: outputName, settings: settings, earphone: earphone)
        record.goalDuration = goalDuration
        record.diagnostics = PlaybackDiagnostics(startSeconds: 0)
        sessions = settings.plannedSessions
        lastUptime = uptime
    }
    public init(resuming resume: SessionResume, outputName: String, now: Date, uptime: Double) {
        record = resume.record
        if record.diagnostics == nil { record.diagnostics = PlaybackDiagnostics(startSeconds: record.elapsedSeconds) }
        record.previousOutcome = record.outcome
        record.previousOutput = String(record.outputName.prefix(128))
        record.outputName = outputName
        record.outcome = .active
        record.endedAt = nil
        record.updatedAt = now
        record.completedSessions = resume.run.completedSessions
        sessions = resume.run.sessions
        lastUptime = uptime
        currentElapsed = resume.offset
        currentSignal = min(record.signalSeconds, PlaybackTiming.signalTime(elapsed: currentElapsed, program: record.settings.selectedProgram))
        completedElapsed = Double(resume.run.completedMinutes * 60)
        completedSignal = record.signalSeconds - currentSignal
    }
    public mutating func update(snapshot: AudioSnapshot, phase: SessionPhase, gain: Double, now: Date, uptime: Double,
                                restUntil: Date? = nil) {
        guard record.outcome == .active else { return }
        record.restUntil = restUntil
        let delta = uptime.isFinite && lastUptime.isFinite ? max(0, uptime - lastUptime) : 0
        switch self.phase {
        case .preparing: record.preparingSeconds += delta
        case .paused: record.pausedSeconds += delta
        case .resting: record.betweenRestSeconds += delta
        case .playing: break
        }
        lastUptime = uptime; self.phase = phase; record.updatedAt = now
        let limit = record.goalDuration ?? Double(sessions[min(record.completedSessions, sessions.count - 1)] * 60)
        if snapshot.elapsed.isFinite { currentElapsed = min(limit, max(currentElapsed, snapshot.elapsed)) }
        if snapshot.sound.isFinite { currentSignal = min(currentElapsed, max(currentSignal, snapshot.sound)) }
        record.elapsedSeconds = completedElapsed + currentElapsed
        record.signalSeconds = completedSignal + currentSignal
        if (try? GainPolicy.validate(gain)) != nil {
            record.minimumGainDB = min(record.minimumGainDB, gain)
            record.maximumGainDB = max(record.maximumGainDB, gain)
        }
    }
    public mutating func noteRender(_ kind: PlaybackEvent.Kind, at seconds: Double, milliseconds: Double, rate: Double) {
        guard record.outcome == .active, kind != .listener, seconds >= 0 else { return }
        record.diagnostics?.add(PlaybackEvent(kind: kind, seconds: completedElapsed + seconds,
                                              milliseconds: milliseconds, sampleRate: rate))
    }
    public mutating func noteOverflow(_ count: UInt32) {
        if record.outcome == .active { record.diagnostics?.noteOverflow(count) }
    }
    public mutating func markGap(rate: Double? = nil) {
        guard record.outcome == .active, phase == .playing else { return }
        let program = record.settings.selectedProgram
        let stage = program == .fullCycle ? Cycle.step(at: currentElapsed) : Int(program.step)
        record.diagnostics?.add(PlaybackEvent(kind: .listener, seconds: record.elapsedSeconds,
                                              milliseconds: 0, sampleRate: rate, stage: stage))
    }
    public mutating func completeSession() {
        guard record.outcome == .active, currentElapsed > 0,
              record.completedSessions < sessions.count else { return }
        completedElapsed = record.elapsedSeconds; completedSignal = record.signalSeconds
        record.completedSessions += 1; currentElapsed = 0; currentSignal = 0
    }
    public mutating func finish(_ outcome: SessionOutcome, at now: Date) {
        guard record.outcome == .active, outcome != .active else { return }
        record.outcome = outcome; record.endedAt = now; record.updatedAt = now
    }
}

public struct SessionHistory: Codable, Equatable, Sendable {
    public static let limit = 500
    public var schemaVersion = 1
    // Optional for histories written before profiles. Keep the lifetime totals
    // and their checkpoints together in a single atomic history write.
    public var earphones: EarphoneLibrary?
    public private(set) var records: [SessionRecord] = []
    public init() {}

    private func selectedSessions(_ ids: Set<UUID>, matching accepts: (SessionRecord) -> Bool) throws
        -> (indices: [Int], seconds: Double) {
        let indices = records.indices.filter { ids.contains(records[$0].id) }
        guard !ids.isEmpty, indices.count == ids.count, indices.allSatisfy({ accepts(records[$0]) }) else {
            throw CinderError.audio("Review the selected sessions and profile.")
        }
        for index in indices { try records[index].validate() }
        return (indices, indices.reduce(0.0) { $0 + records[$1].signalSeconds })
    }

    public mutating func linkSessions(_ ids: Set<UUID>, to profileID: UUID) throws {
        guard var library = earphones, let profile = library.profiles.first(where: { $0.id == profileID }) else {
            throw CinderError.audio("Review the selected sessions and profile.")
        }
        let (indices, seconds) = try selectedSessions(ids, matching: \.canLinkEarphones)
        library.credit(profileID, seconds: seconds)
        try library.validate()
        for index in indices {
            records[index].earphoneID = profileID
            records[index].earphoneName = profile.name
            records[index].goalDuration = records[index].detachedGoalDuration
            records[index].detachedGoalDuration = nil
        }
        earphones = library
    }

    public mutating func unlinkSessions(_ ids: Set<UUID>, from profileID: UUID) throws {
        let (indices, seconds) = try selectedSessions(ids) { $0.earphoneID == profileID && $0.canUnlinkEarphones }
        try earphones?.removeCredit(profileID, seconds: seconds)
        for index in indices {
            records[index].earphoneID = nil
            records[index].earphoneName = nil
            records[index].detachedGoalDuration = records[index].goalDuration
            records[index].goalDuration = nil
        }
    }

    public mutating func upsert(_ record: SessionRecord) {
        // A checkpoint can advance a run, but cannot change which profile owns its signal time.
        let previous = records.first { $0.id == record.id }
        if let previous, previous.earphoneID != record.earphoneID || previous.signalSeconds > record.signalSeconds { return }
        if let id = record.earphoneID {
            earphones?.credit(id, seconds: record.signalSeconds - (previous?.signalSeconds ?? 0))
        }
        records.removeAll { $0.id == record.id }
        records.insert(record, at: 0)
        records.sort { $0.startedAt > $1.startedAt }
        // An adjusted system clock can put the live checkpoint at the end.
        // Keep it until the final upsert to avoid counting its frames twice.
        if records.count > Self.limit {
            let last = records.count - 1
            records.remove(at: record.outcome == .active && records[last].id == record.id ? last - 1 : last)
        }
    }
    public mutating func recoverInterrupted() -> Bool {
        var changed = false
        for index in records.indices where records[index].outcome == .active {
            records[index].outcome = .interrupted
            records[index].endedAt = records[index].updatedAt
            changed = true
        }
        return changed
    }
    public func validate() throws {
        guard schemaVersion == 1, records.count <= Self.limit,
              Set(records.map(\.id)).count == records.count else { throw CinderError.audio("Invalid session history.") }
        for record in records { try record.validate() }
        try earphones?.validate()
    }
}
