import SwiftUI

struct TerminalSettingsView: View {
    @ObservedObject var model: AppModel
    @State private var launchFailed = false
    @State private var opening = false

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
                    example("status", "Terminal status example")
                    example("ui quick", "Quick Play")
                    example("compact", "Compact Player")
                    example("exit", "Terminal exit example")
                }
            }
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
