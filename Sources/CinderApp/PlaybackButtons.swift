import SwiftUI
import CinderCore

/// The main window and menu bar share the same transport and command guards.
struct PlaybackButtons: View {
    @ObservedObject var model: AppModel
    var editing = false

    @Environment(\.colorScheme) private var scheme
    @Environment(\.cinderTheme) private var theme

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
                .tint(Color.playbackButtonTint(theme, scheme))
            stop.buttonStyle(PlaybackButtonStyle())
        }.controlSize(.large).font(.headline)
    }
}
