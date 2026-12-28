import SwiftUI

struct TerminalSettingsView: View {
    @ObservedObject var model: AppModel
    @State private var launchFailed = false
    @State private var opening = false
    var registration: TerminalRegistration = .current
    @State private var status: TerminalRegistration.Status = .available
    @State private var registrationFailed = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Panel(title: model.t("Terminal"), accessory: {
                Text("WIP").font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
                    .accessibilityLabel(model.t("CLI support notice"))
            }) {
                Text(model.t("CLI support notice")).foregroundStyle(.secondary)
                Text(model.t("Terminal prompt help"))
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: openPrompt) {
                    Label(model.t("Open in Terminal"), systemImage: "terminal")
                }
                .controlSize(.large)
                .disabled(opening)
                if launchFailed {
                    Label(model.t("Terminal launch failed"), systemImage: "exclamationmark.triangle")
                        .fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                    example("quickset", "Quick Play")
                    example("status", "Terminal status example")
                    example("ui", "Terminal main example")
                    example("compact", "Compact Player")
                    example("exit", "Terminal exit example")
                }
            }
            Panel(title: model.t("Terminal command"), compact: true) {
                HStack(spacing: 12) {
                    Text(verbatim: "~/.local/bin/cinder").monospaced().textSelection(.enabled)
                    Spacer()
                    if status == .available || status == .registered {
                        let remove = status == .registered
                        Button(model.t(remove ? "Remove command" : "Register command")) {
                            do {
                                if remove { try registration.unregister() }
                                else { try registration.register() }
                                registrationFailed = false
                            } catch { registrationFailed = true }
                            status = registration.status
                        }
                        .controlSize(.large)
                    }
                }
                Text(model.t(registrationMessage)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if status == .registered {
                    Text(verbatim: #"export PATH="$PATH:$HOME/.local/bin""#)
                        .monospaced().textSelection(.enabled)
                }
            }
        }
        .onAppear { status = registration.status }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { status = registration.status; registrationFailed = false }
        }
    }

    private var registrationMessage: String {
        if registrationFailed { return "Terminal registration failed" }
        return switch status {
        case .available: "Terminal registration help"
        case .registered: "Terminal path help"
        case .occupied: "Terminal command conflict"
        case .unavailable: "Terminal registration failed"
        }
    }

    private func example(_ command: String, _ description: String) -> some View {
        GridRow {
            Text(verbatim: command).monospaced().textSelection(.enabled)
            Text(model.t(description)).foregroundStyle(.secondary)
        }
    }

    private func openPrompt() {
        let workspace = NSWorkspace.shared
        guard let script = Bundle.main.url(forResource: "Cinder", withExtension: "command"),
              FileManager.default.isExecutableFile(atPath: script.path),
              let terminal = workspace.urlForApplication(withBundleIdentifier: "com.apple.Terminal")
        else { launchFailed = true; return }
        launchFailed = false
        opening = true
        Task { @MainActor in
            defer { opening = false }
            do {
                _ = try await workspace.open([script], withApplicationAt: terminal,
                                             configuration: NSWorkspace.OpenConfiguration())
            } catch { launchFailed = true }
        }
    }
}
