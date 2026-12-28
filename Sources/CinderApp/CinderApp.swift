#if !CINDER_CLI_ONLY
import SwiftUI
import AppKit
import CinderCore

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel? {
        didSet {
            guard let model, model !== oldValue else { return }
            do { try model.listenForTerminalCommands() }
            catch { NSLog("Cinder terminal controls unavailable: %@", error.localizedDescription) }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationDidBecomeActive(_ notification: Notification) { model?.active(true) }
    func applicationDidResignActive(_ notification: Notification) { model?.active(false) }
    func applicationWillTerminate(_ notification: Notification) { model?.shutdown() }
}

@MainActor struct CinderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model: AppModel
    init() {
        let model = CinderEntry.launch.model()
        _model = StateObject(wrappedValue: model)
    }
    private let compactFirst = CinderEntry.launch.window == .compact

    var body: some Scene {
        window(compact: compactFirst)
            .commands { PlaybackCommands(model: model) }
        window(compact: !compactFirst)
        MenuBarExtra {
            MenuBarStatusView(model: model)
        } label: {
            MenuBarLabel(model: model)
                .modifier(WindowCommands(model: model, delegate: delegate))
        }
        .menuBarExtraStyle(.window)
    }

    private func window(compact: Bool) -> some Scene {
        Window(compact ? model.t("Compact Player") : model.appDisplayName, id: compact ? "compact" : "main") {
            Group {
                if compact { CompactPlayerView(model: model) }
                else { mainContent }
            }
            .modifier(WindowCommands(model: model, delegate: delegate))
        }
        .defaultSize(width: compact ? 356 : 1280, height: compact ? 250 : 800)
        .windowResizability(compact ? .contentSize : .automatic)
    }

    private var mainContent: some View {
        RootView(model: model)
            .modifier(LaunchUpdateOffer(model: model, updates: model.updates))
            .frame(minWidth: 1180, minHeight: 740)
            .onAppear {
                model.mainWindowVisible(true)
            }
            .onDisappear { model.mainWindowVisible(false) }
            .onChange(of: model.language) { _, _ in model.saveUI() }
            .onChange(of: model.needle) { _, _ in model.saveUI() }
    }
}

private struct WindowCommands: ViewModifier {
    let model: AppModel
    let delegate: AppDelegate
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.onAppear { [model, openWindow, delegate] in
            model.presentWindow = { [weak model] destination in
                guard let model else { return }
                if destination == .hide {
                    NSApp.hide(nil)
                    return
                }
                model.selectWindow(destination)
                NSApp.unhide(nil)
                openWindow(id: destination == .compact ? "compact" : "main")
                NSApp.activate()
            }
            if delegate.model !== model {
                delegate.model = model
                model.applyNativeAppearance()
                // A terminal launch may receive no macOS open-application event.
                DispatchQueue.main.async {
                    openWindow(id: CinderEntry.launch.window == .compact ? "compact" : "main")
                    NSApp.activate()
                }
            }
        }
    }
}
#endif
