/// Live controls belong to a single session and never enter presets or schedules.
public struct BandBoost: Equatable, Sendable {
    public enum Band: Int32, CaseIterable, Sendable {
        case off = 0, bass = 100, mids = 1000, treble = 8000
        public var frequency: String {
            rawValue >= 1000 ? "\(rawValue / 1000) kHz" : "\(rawValue) Hz"
        }
        public var label: String {
            switch self {
            case .off: return "Off"
            case .bass: return "Bass"
            case .mids: return "Mids"
            case .treble: return "Treble"
            }
        }
    }

    public static let levels = 1...6
    public let band: Band
    public let db: Int

    public init(_ band: Band = .off, db: Int = 1) {
        self.band = band
        self.db = band == .off ? 0 : min(Self.levels.upperBound, max(Self.levels.lowerBound, db))
    }
}
