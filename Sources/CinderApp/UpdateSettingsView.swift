import SwiftUI
import CinderCore

@MainActor private func stableTitle(_ model: AppModel, version: String) -> String {
    String(format: model.t("Cinder %@ is now available on Stable"), version)
}

struct LaunchUpdateOffer: ViewModifier {
    @ObservedObject var model: AppModel
    @ObservedObject var updates: UpdateCheck
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content
            .onAppear { if !model.terminal { updates.checkAtLaunch(model.updateChannel) } }
            .alert(updates.stableVersion.map { stableTitle(model, version: $0) } ?? "",
                   isPresented: $updates.showingStableOffer, presenting: updates.stableVersion) { version in
                Button(model.t("Switch to Stable")) { model.switchToStable(version) }
                Button(model.t("Later"), role: .cancel) {}
            } message: { _ in
                Text(model.t("Switch channels to get stable updates. Choose when to install in Settings → Updates."))
            }
            .alert(model.t("Update available"), isPresented: $updates.showingLaunchOffer,
                   presenting: updates.available) { update in
                if update.archiveSize != nil && model.updateInstaller.supported {
                    Button(model.t("Install Now")) { model.installUpdate(update) }
                        .disabled(model.updateBusy)
                } else {
                    Button(model.t("View release on GitHub")) { openURL(update.page) }
                }
                Button(model.t("Later"), role: .cancel) {}
            } message: { update in
                let manual = update.archiveSize == nil || !model.updateInstaller.supported
                let detail = manual ? "This update requires a manual install."
                    : model.updateBusy ? "Finish playback and cancel pending sessions before installing."
                    : "Cinder will download, verify and install the update, then reopen."
                Text("Cinder " + update.displayVersion + "\n\n" + model.t(detail)
                     + "\n" + model.t("You can update later in Settings → Updates."))
            }
    }
}

struct UpdateSettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var updates: UpdateCheck

    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            Panel(title: model.t("Update channel")) {
                if let version = updates.stableVersion {
                    Label(stableTitle(model, version: version), systemImage: "checkmark.seal")
                        .font(.headline).fixedSize(horizontal: false, vertical: true)
                    Text(model.t("Select Stable below to check for updates. Installation is a separate step."))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Picker(model.t("Update channel"), selection: Binding(
                    get: { model.updateChannel },
                    set: { model.selectUpdateChannel($0) }
                )) {
                    Text(model.t("Beta")).tag(UpdateChannel.beta)
                        .help(model.t("Try new features and fixes before the stable release."))
                        .accessibilityHint(Text(model.t("Try new features and fixes before the stable release.")))
                    Text(model.t("Stable")).tag(UpdateChannel.stable)
                        #if arch(x86_64)
                        .disabled(true)
                        .help(model.t("Intel beta availability"))
                        .accessibilityHint(Text(model.t("Intel beta availability")))
                        #else
                        .help(model.t("Official versions published after release validation."))
                        .accessibilityHint(Text(model.t("Official versions published after release validation.")))
                        #endif
                }
                .pickerStyle(.radioGroup).labelsHidden()
                .disabled(model.installingUpdate || updates.transfer == .downloading)
                Label(model.t("Channel choice is saved automatically."), systemImage: "internaldrive")
                    .font(.callout).foregroundStyle(.secondary)
                    .help(model.t("Changing this choice keeps your installed app and playback unchanged."))
                    .accessibilityHint(Text(model.t("Changing this choice keeps your installed app and playback unchanged.")))
            }
            Panel(title: model.t("Installed app")) {
                Text(model.appDisplayName).font(.title3.weight(.semibold))
                Text(Identity.displayVersion)
                    .monospaced().textSelection(.enabled)
                #if arch(x86_64)
                Text(model.t("Intel beta availability"))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                #endif
                Divider()
                UpdateResultView(model: model, updates: updates)
            }
        }
    }
}

private struct UpdateResultView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var updates: UpdateCheck

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch updates.state {
            case .idle, .checking:
                HStack {
                    ProgressView().controlSize(.small)
                    Text(model.t("Checking GitHub…"))
                }
            case .failed:
                Text(model.t(updates.stableVersion == nil
                             ? "Could not check GitHub. Try again later."
                             : "Could not check for beta updates. Try again later."))
            case .result(.noRelease), .result(.current):
                if updates.stableVersion != nil {
                    Text(model.t("No newer beta is available."))
                } else if updates.state == .result(.current) {
                    Label(model.t("No newer release found."), systemImage: "checkmark.circle")
                } else {
                    Text(model.t("No releases on this channel yet."))
                }
            case .result(.incompatible):
                Text(model.t("No disk image for this Mac."))
            case .result(.available(let update)):
                Label(model.t("Update available"), systemImage: "arrow.down.circle").font(.headline)
                HStack {
                    Text(update.displayVersion).monospaced()
                    Text(update.published, style: .date)
                }
                if model.installingUpdate {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(model.t("Updating Cinder…"))
                    }
                } else {
                    if update.archiveSize != nil && model.updateInstaller.supported {
                        Button(model.t("Install Now")) { model.installUpdate(update) }
                            .buttonStyle(PlaybackButtonStyle(prominent: true))
                            .disabled(model.updateBusy || updates.transfer == .downloading)
                        Text(model.t(model.updateBusy ? "Finish playback and cancel pending sessions before installing."
                                                   : "Cinder will download, verify and install the update, then reopen."))
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(model.t("This update requires a manual install."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    download(update)
                }
            }
            Button(model.t("Check for Updates")) { updates.check(model.updateChannel, source: .settings) }
                .disabled(model.installingUpdate || updates.state == .checking || updates.transfer == .downloading)
            Link(updates.available == nil ? model.t("GitHub Releases") : model.t("View release on GitHub"),
                 destination: updates.available?.page ?? ReleaseLookup.releases)
        }
        .onChange(of: model.updateChannel, initial: true) { _, channel in
            if !model.installingUpdate, updates.available == nil, updates.stableVersion == nil,
               updates.terminalSelection == nil, updates.state != .checking {
                updates.check(channel, source: .settings)
            }
        }
    }

    @ViewBuilder private func download(_ update: ReleaseUpdate) -> some View {
        switch updates.transfer {
        case .downloading:
            HStack {
                ProgressView().controlSize(.small)
                Text(model.t("Downloading and verifying…"))
                Button(model.t("Cancel"), action: updates.cancelDownload)
            }
        case .saved(let file):
            Label(model.t("Download verified"), systemImage: "checkmark.circle")
            Button(model.t("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            Text(model.t("Quit Cinder before replacing the app in Applications."))
                .font(.callout).foregroundStyle(.secondary)
        case .idle, .failed, .invalid, .cannotSave:
            if updates.transfer == .invalid {
                Text(model.t("Verification failed. The disk image was discarded."))
            } else if updates.transfer == .cannotSave {
                Text(model.t("Could not save the disk image. Check access to Downloads and free space."))
            } else if updates.transfer == .failed {
                Text(model.t("Download failed. Check your connection and try again."))
            }
            HStack {
                Button(model.t("Download DMG"), action: updates.download)
                Text(ByteCountFormatter.string(fromByteCount: update.size, countStyle: .file))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}
