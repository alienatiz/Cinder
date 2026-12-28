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
    @StateObject private var model = AppModel()
    var body: some Scene {
        Window(Identity.name, id: "main") {
            RootView(model: model)
                .modifier(LaunchUpdateOffer(model: model, updates: model.updates))
                .frame(minWidth: 1180, minHeight: 740)
                .onAppear {
                    delegate.model = model
                    model.mainWindowVisible(true)
                    model.applyNativeAppearance()
                    NSApp.activate()
                }
                .onDisappear { model.mainWindowVisible(false) }
                .onChange(of: model.language) { _, _ in model.saveUI() }
                .onChange(of: model.needle) { _, _ in model.saveUI() }
        }
        .defaultSize(width: 1280, height: 800)
        .commands { PlaybackCommands(model: model) }

        Window(model.t("Compact Player"), id: "compact") {
            CompactPlayerView(model: model)
                .onAppear { delegate.model = model }
        }
        .windowResizability(.contentSize)

        MenuBarExtra {
            MenuBarStatusView(model: model)
        } label: {
            MenuBarLabel(model: model)
                .onAppear { delegate.model = model }
        }
        .menuBarExtraStyle(.window)
    }
}
