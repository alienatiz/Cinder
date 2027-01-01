import Foundation

/// A setup deliberately excludes routing, gain, schedules and file paths.
public struct EarphoneSetup: Codable, Equatable, Sendable {
    public let program: PlaybackProgram
    public let plan: PlaybackPlan
    public let customMinutes: Int
    public let musicSource: MusicSource
    public let musicPreset: PresetMusic

    public init(_ settings: SessionSettings) {
        program = settings.selectedProgram
        plan = settings.selectedPlan
        customMinutes = settings.customDurationMinutes
        musicSource = settings.selectedMusicSource
        musicPreset = settings.selectedMusicPreset
    }

    public func apply(to settings: inout SessionSettings) throws {
        try plan.validatePlayback(customMinutes: customMinutes, program: program)
        settings.hours = try PlaybackDuration.hours(fromMinutes: customMinutes)
        settings.program = program
        settings.playbackPlan = plan
        settings.musicSource = musicSource
        settings.musicPreset = musicPreset
    }
}

public struct EarphoneCheckResult: Codable, Equatable, Sendable {
    public enum Verdict: String, Codable, Sendable, CaseIterable {
        case clear, recheck
        public var label: String { self == .clear ? "No issues heard" : "Check again" }
    }
    public let verdict: Verdict
    public let note: String
    public let date: Date

    public init(verdict: Verdict, note: String, date: Date = Date()) {
        self.verdict = verdict
        self.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        self.date = date
    }
}

public struct EarphoneProfile: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var targetMinutes: Int
    public var setup: EarphoneSetup
    /// Optional reference to the local preset library. Never copy a gain into the setup.
    public var gainPresetID: String?
    public var maximumGainDB: Double?
    public var lastCheck: EarphoneCheckResult?
    public private(set) var signalSeconds: Double = 0
    public var targetSeconds: Double { Double(targetMinutes) * 60 }
    public var progress: Double { min(1, signalSeconds / targetSeconds) }

    public init(name: String, targetMinutes: Int, settings: SessionSettings) {
        id = UUID()
        self.name = name
        self.targetMinutes = targetMinutes
        setup = EarphoneSetup(settings)
    }

    public static func validName(_ name: String) -> Bool {
        (1...64).contains(name.count) && name.utf8.count <= 256 &&
            name == name.trimmingCharacters(in: .whitespacesAndNewlines) &&
            !name.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    func validate() throws {
        guard Self.validName(name) else { throw CinderError.audio("Enter a name of 1–64 characters.") }
        if let gainPresetID, UUID(uuidString: gainPresetID) == nil {
            throw CinderError.audio("Invalid session record.")
        }
        if let lastCheck {
            guard lastCheck.date.timeIntervalSince1970.isFinite,
                  lastCheck.note.count <= 240, lastCheck.note.utf8.count <= 2048 else {
                throw CinderError.audio("Invalid session record.")
            }
        }
        if let maximumGainDB { try GainPolicy.validate(maximumGainDB) }
        _ = try PlaybackDuration.hours(fromMinutes: targetMinutes)
        guard signalSeconds.isFinite, (0...1_000_000_000_000).contains(signalSeconds) else {
            throw CinderError.audio("Invalid session record.")
        }
        try setup.plan.validatePlayback(customMinutes: setup.customMinutes, program: setup.program)
    }

    mutating func addSignal(_ seconds: Double) { signalSeconds += max(0, seconds) }

    mutating func removeSignal(_ seconds: Double) throws {
        let remaining = signalSeconds - seconds
        // Checkpoints accumulate fractional frames. Ignore rounding at the zero boundary only.
        guard remaining >= -0.000001 else { throw CinderError.audio("Invalid session record.") }
        signalSeconds = max(0, remaining)
    }
}

public struct EarphoneLibrary: Codable, Equatable, Sendable {
    public private(set) var profiles: [EarphoneProfile] = []
    public var selectedID: UUID?
    public var selected: EarphoneProfile? { profiles.first { $0.id == selectedID } }
    public init() {}

    public mutating func save(_ profile: EarphoneProfile) throws {
        var updated = self
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            updated.profiles[index].name = profile.name
            updated.profiles[index].targetMinutes = profile.targetMinutes
            updated.profiles[index].setup = profile.setup
            updated.profiles[index].gainPresetID = profile.gainPresetID
            updated.profiles[index].maximumGainDB = profile.maximumGainDB
            updated.profiles[index].lastCheck = profile.lastCheck
        } else {
            updated.profiles.append(profile)
        }
        updated.selectedID = profile.id
        try updated.validate()
        self = updated
    }

    public mutating func remove(_ id: UUID) {
        profiles.removeAll { $0.id == id }
        if selectedID == id { selectedID = nil }
    }

    public mutating func unlinkGainPreset(_ id: String) {
        for index in profiles.indices where profiles[index].gainPresetID == id {
            profiles[index].gainPresetID = nil
        }
    }

    mutating func credit(_ id: UUID, seconds: Double) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[index].addSignal(seconds)
    }

    mutating func removeCredit(_ id: UUID, seconds: Double) throws {
        // Deleting a profile already removed its total. A reused name is a different profile.
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        try profiles[index].removeSignal(seconds)
    }

    public func validate() throws {
        guard profiles.count <= 100 else { throw CinderError.audio("You can save up to 100 earphone profiles.") }
        let names = profiles.map { $0.name.folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX")) }
        guard Set(names).count == names.count else { throw CinderError.audio("An earphone profile already uses this name.") }
        guard Set(profiles.map(\.id)).count == profiles.count, selectedID == nil || selected != nil else {
            throw CinderError.audio("Invalid session record.")
        }
        try profiles.forEach { try $0.validate() }
    }
}
