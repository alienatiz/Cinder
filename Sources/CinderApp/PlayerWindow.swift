enum PlayerWindow: String {
    case main, compact

    init?(_ destination: TerminalWindow) {
        switch destination {
        case .compact: self = .compact
        case .main, .quick, .music, .output, .settings, .theme: self = .main
        case .hide: return nil
        }
    }

    var other: Self { self == .main ? .compact : .main }

    @MainActor func show(open: (String) -> Void, dismiss: (String) -> Void) {
        // Keep a player window available throughout the handoff.
        open(rawValue)
        dismiss(other.rawValue)
    }
}
