import SwiftUI
import CinderCore

extension Color {
    static let systemLightBlue = "#005DBB"

    static func playbackAccent(_ theme: ThemeDocument?, _ scheme: ColorScheme) -> Color {
        Color(hex: theme?.colors["accent"] ?? (scheme == .light ? systemLightBlue : "#FFAC54"))
    }

    static func meterFill(_ theme: ThemeDocument?, _ scheme: ColorScheme) -> Color {
        theme.map { Color(hex: $0.colors["meter.fill"]!) } ?? playbackAccent(nil, scheme)
    }

    static func playbackButtonTint(_ theme: ThemeDocument?, _ scheme: ColorScheme) -> Color {
        // The bright dark-mode ring needs a deeper shade under white button text.
        if theme == nil && scheme == .dark { return Color(hex: "#B74312") }
        return playbackAccent(theme, scheme)
    }

    static func controlTint(_ theme: ThemeDocument?, _ scheme: ColorScheme) -> Color {
        if theme == nil && scheme == .dark { return .accentColor }
        return playbackAccent(theme, scheme)
    }

    init(hex: String) {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0xE3AD59
        self.init(.sRGB, red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255, opacity: 1)
    }
}
private struct ThemeKey: EnvironmentKey { static let defaultValue: ThemeDocument? = nil }
extension EnvironmentValues {
    var cinderTheme: ThemeDocument? {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// Use the system bezel and keyboard behavior unless the user supplied a button palette.
struct PlaybackButtonStyle: PrimitiveButtonStyle {
    @Environment(\.cinderTheme) private var theme
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        if let theme {
            Button(configuration).buttonStyle(CinderButtonStyle(theme: theme, prominent: prominent))
        } else if prominent {
            Button(configuration).buttonStyle(.borderedProminent)
        } else {
            Button(configuration).buttonStyle(.bordered)
        }
    }
}

private struct CinderButtonStyle: ButtonStyle {
    let theme: ThemeDocument
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var size
    var prominent = false
    func makeBody(configuration: Configuration) -> some View {
        let foreground = Color(hex: theme.colors[prominent ? "selection.foreground" : "control.foreground"]!)
        let background = Color(hex: theme.colors[prominent ? "selection.background" : "control.background"]!)
        return configuration.label
            .padding(.horizontal, size == .small ? 6 : 12)
            .padding(.vertical, size == .large ? 8 : 5)
            .foregroundStyle(foreground)
            .background(RoundedRectangle(cornerRadius: 7).fill(background))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(foreground.opacity(configuration.isPressed ? 0.45 : 0.18)))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: 7))
            .transaction { $0.animation = nil; $0.disablesAnimations = true }
    }
}
