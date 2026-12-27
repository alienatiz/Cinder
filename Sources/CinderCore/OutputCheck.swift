/// Raw values match CinderCheckMode in CinderDSP.h.
public enum OutputCheck: Int32, CaseIterable, Sendable {
    case mono, left, right, alternate, stereo, inverted, sweep, bass, silence

    public static let earphoneChecks: [Self] = [.alternate, .mono, .bass, .sweep, .inverted, .silence]

    public var label: String {
        switch self {
        case .mono: "Mono pink noise"
        case .left: "Left only"
        case .right: "Right only"
        case .alternate: "Left then right"
        case .stereo: "Stereo noise"
        case .inverted: "Inverted polarity"
        case .sweep: "Frequency sweep"
        case .bass: "Bass sweep"
        case .silence: "Digital silence"
        }
    }
    public var requiresStereo: Bool {
        switch self {
        case .left, .right, .alternate, .stereo, .inverted: true
        default: false
        }
    }
    public var hint: String {
        switch self {
        case .mono: "The same noise plays on both channels."
        case .left, .right: "Only the selected channel should play."
        case .alternate: "Compare the same noise on the left, then the right. Each side lasts 2.5 seconds."
        case .stereo: "Each channel plays a different noise sample."
        case .inverted: "The right channel has reversed polarity. Compare with mono."
        case .sweep, .bass: "A rising tone lets you check for rattles or breaks."
        case .silence: "The app sends zeros. Check for background noise in the output path."
        }
    }
}
