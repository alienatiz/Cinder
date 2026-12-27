import SwiftUI
import CinderCore

struct UpdateSettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            Panel(title: model.t("Update channel")) {
                Picker(model.t("Update channel"), selection: Binding(
                    get: { model.updateChannel },
                    set: { model.selectUpdateChannel($0) }
                )) {
                    Text(model.t("Development")).tag(UpdateChannel.dev)
                        .help(model.t("Development versions for trying new features and fixes."))
                        .accessibilityHint(Text(model.t("Development versions for trying new features and fixes.")))
                    Text(model.t("Stable")).tag(UpdateChannel.stable)
                        .help(model.t("Official versions published after release validation."))
                        .accessibilityHint(Text(model.t("Official versions published after release validation.")))
                }
                .pickerStyle(.radioGroup).labelsHidden()
                Label(model.t("Channel choice is saved automatically."), systemImage: "internaldrive")
                    .font(.callout).foregroundStyle(.secondary)
                    .help(model.t("Changing this choice keeps your installed app and playback unchanged."))
                    .accessibilityHint(Text(model.t("Changing this choice keeps your installed app and playback unchanged.")))
            }
            Panel(title: model.t("Installed app")) {
                Text(Identity.name).font(.title3.weight(.semibold))
                Text(Identity.version)
                    .monospaced().textSelection(.enabled)
                Divider()
                UpdateResultView(model: model, updates: model.updates)
            }
        }
    }
}

private struct UpdateResultView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var updates: UpdateCheck

    private var available: ReleaseUpdate? {
        if case .result(.available(let update)) = updates.state { return update }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch updates.state {
            case .idle, .checking:
                HStack {
                    ProgressView().controlSize(.small)
                    Text(model.t("Checking GitHub…"))
                }
            case .failed:
                Text(model.t("Could not check GitHub. Try again later."))
            case .result(.noRelease):
                Text(model.t("No releases on this channel yet."))
            case .result(.current):
                Label(model.t("No newer release found."), systemImage: "checkmark.circle")
            case .result(.incompatible):
                Text(model.t("No disk image for this Mac."))
            case .result(.available(let update)):
                Label(model.t("Update available"), systemImage: "arrow.down.circle").font(.headline)
                HStack {
                    Text(update.version).monospaced()
                    Text(update.published, style: .date)
                }
            }
            Button(model.t("Check for Updates")) { updates.check(model.updateChannel) }
                .disabled(updates.state == .checking)
            Link(available == nil ? model.t("GitHub Releases") : model.t("View release on GitHub"),
                 destination: available?.page ?? ReleaseLookup.releases)
        }
        .onChange(of: model.updateChannel, initial: true) { _, channel in
            if updates.state != .checking { updates.check(channel) }
        }
    }
}
