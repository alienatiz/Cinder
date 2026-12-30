import SwiftUI
import CinderCore

extension ThemeDocument {
    func playbackTheme(from builtIns: [ThemeDocument]) -> ThemeDocument {
        guard id == "custom" else { return self }
        // Older edits to unrelated colors copied the entire built-in palette.
        let source: String
        switch (colors["selection.background"], colors["selection.foreground"]) {
        case ("#F0B561", "#17212B"): source = "cinder-dark"
        case ("#9A4300", "#FFFFFF"): source = "cinder-light"
        default: return self
        }
        guard let current = builtIns.first(where: { $0.id == source }),
              colors["window.background"] == current.colors["window.background"] else { return self }
        var display = self
        display.colors["selection.background"] = current.colors["selection.background"]
        display.colors["selection.foreground"] = current.colors["selection.foreground"]
        return display
    }
}

/// The main window and menu bar share the same transport and command guards.
struct PlaybackButtons: View {
    @ObservedObject var model: AppModel
    @Environment(\.cinderTheme) private var theme
    var editing = false

    private var primary: some View {
        let hint = editing ? model.t("Apply the duration to start.") : model.startIssue
        return Button(action: model.performPrimaryPlaybackAction) {
            Label(model.t(model.primaryPlaybackTitle), systemImage: model.state == .playing || model.musicTransport.playing ? "pause.fill" : "play.fill")
                .frame(minWidth: 90, minHeight: 24)
        }
        .disabled(editing || !model.canPerformPrimaryPlaybackAction)
        .accessibilityHint(Text(hint ?? ""))
        .help(hint ?? model.t(model.primaryPlaybackTitle))
    }

    private var stop: some View {
        Button(action: model.stop) {
            Label(model.t(model.armed == nil ? "Stop" : "Cancel Schedule"), systemImage: "stop.fill")
                .frame(minWidth: 70, minHeight: 24)
        }.disabled(!model.canStop)
    }

    var body: some View {
        HStack(spacing: 12) {
            primary.buttonStyle(PlaybackButtonStyle(prominent: true))
                .environment(\.cinderTheme, theme?.playbackTheme(from: model.themes))
            stop.buttonStyle(PlaybackButtonStyle())
        }.controlSize(.large).font(.headline)
    }
}
