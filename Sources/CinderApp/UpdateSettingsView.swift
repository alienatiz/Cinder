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
                Label(model.t("Updates are not available yet"), systemImage: "clock")
                    .help(model.t("Update availability help"))
                    .accessibilityHint(Text(model.t("Update availability help")))
            }
        }
    }
}
