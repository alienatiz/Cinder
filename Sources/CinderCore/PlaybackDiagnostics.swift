import Foundation

public struct PlaybackEvent: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case timeline, delay, silence, listener
        public var label: String {
            switch self {
            case .timeline: "Timeline jump"
            case .delay: "Late render"
            case .silence: "Silent noise"
            case .listener: "Listener mark"
            }
        }
    }
    public let kind: Kind
    /// Elapsed plan time, including cycle rests but excluding pauses and time between sessions.
    public let seconds: Double
    public let milliseconds: Double
    public let sampleRate: Double?

    public internal(set) var stage: Int?

    var valid: Bool {
        guard stage.map(Cycle.names.indices.contains) ?? true,
              sampleRate.map({ PlaybackRate.native.contains($0) }) ?? true,
              (0...1_000_000_000).contains(seconds), milliseconds.isFinite else { return false }
        if kind == .listener { return milliseconds == 0 }
        guard sampleRate != nil, stage == nil else { return false }
        switch kind {
        case .timeline: return milliseconds != 0
        case .delay: return milliseconds >= 50
        case .silence: return milliseconds == 50
        case .listener: return false
        }
    }
}

public struct PlaybackDiagnostics: Codable, Equatable, Sendable {
    public static let limit = 8
    public private(set) var detected = 0
    public private(set) var marks = 0
    public private(set) var overflow = 0
    public private(set) var recent: [PlaybackEvent] = []
    public let startSeconds: Double

    init(startSeconds: Double) { self.startSeconds = startSeconds }

    mutating func add(_ event: PlaybackEvent) {
        guard event.valid else { return }
        if event.kind == .listener { marks += 1 } else { detected += 1 }
        if recent.count == Self.limit { recent.removeFirst() }
        recent.append(event)
    }
    mutating func noteOverflow(_ count: UInt32) { overflow += Int(count) }

    var valid: Bool {
        let counts = [detected, marks, overflow]
        guard counts.allSatisfy({ (0...Int.max / 4).contains($0) }),
              (0...1_000_000_000).contains(startSeconds),
              recent.count == min(Self.limit, detected + marks),
              recent.allSatisfy(\.valid) else { return false }
        let marked = recent.filter { $0.kind == .listener }.count
        return marked <= marks && recent.count - marked <= detected
    }
}
