import SwiftUI
import CinderCore

extension Color {
    static func systemPlaybackAccent(_ scheme: ColorScheme) -> String {
        scheme == .dark ? "#66B2FF" : "#005DBB"
    }

    static func systemButtonBackground(_ scheme: ColorScheme) -> String {
        // White button labels need a deeper blue than the ring on dark backgrounds.
        scheme == .dark ? "#0C70D6" : systemPlaybackAccent(scheme)
    }

    static func playbackAccent(_ theme: ThemeDocument?, _ scheme: ColorScheme) -> Color {
        Color(hex: theme?.colors["accent"] ?? systemPlaybackAccent(scheme))
    }

    static func meterFill(_ theme: ThemeDocument?, _ scheme: ColorScheme) -> Color {
        theme.map { Color(hex: $0.colors["meter.fill"]!) } ?? playbackAccent(nil, scheme)
    }

    init(hex: String) {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0xE3AD59
        self.init(.sRGB, red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255, opacity: 1)
    }
}
extension AppModel {
    var secondaryText: Color {
        customTheme.map { Color(hex: $0.colors["text.secondary"]!) } ?? .primary.opacity(0.76)
    }
}

private struct ThemeKey: EnvironmentKey { static let defaultValue: ThemeDocument? = nil }
extension EnvironmentValues {
    @Entry var menuBarControls = false

    var cinderTheme: ThemeDocument? {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// Keep the native bezel, focus ring and hit area when switching palettes.
struct PlaybackButtonStyle: PrimitiveButtonStyle {
    @Environment(\.cinderTheme) private var theme
    @Environment(\.menuBarControls) private var menuBarControls
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme
    @Environment(\.controlActiveState) private var activeState
    @Environment(\.isEnabled) private var isEnabled
    var prominent = false

    private var prominentText: Color {
        // macOS drops the prominent fill when another window has focus.
        guard activeState != .inactive else { return .primary }
        return theme.map { Color(hex: $0.colors["selection.foreground"]!) } ?? .white
    }

    func makeBody(configuration: Configuration) -> some View {
        if #available(macOS 26, *), menuBarControls, !reduceTransparency,
           contrast != .increased, theme?.id != "high-contrast" {
            // A menu panel can respond to clicks while the main window is inactive.
            Button(configuration)
                .buttonStyle(.glass)
                .tint(nil)
                .foregroundStyle(prominent && isEnabled ? Color.playbackAccent(theme, scheme) : Color.primary)
                .environment(\.controlActiveState, .active)
        } else if prominent && isEnabled {
            Button(configuration)
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: theme?.colors["selection.background"] ?? Color.systemButtonBackground(scheme)))
                .foregroundStyle(prominentText)
        } else {
            Button(configuration)
                .buttonStyle(.bordered)
                .tint(nil)
                .foregroundStyle(theme.map { Color(hex: $0.colors["control.foreground"]!) } ?? .primary)
        }
    }
}
