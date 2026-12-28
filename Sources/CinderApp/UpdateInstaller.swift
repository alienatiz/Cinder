import CinderCore
import Foundation

@MainActor protocol UpdateInstalling {
    var supported: Bool { get }
    func install(_ release: ReleaseUpdate, completion: @escaping () -> Void) throws
}

#if CINDER_CLI_ONLY
@MainActor struct UpdateInstaller: UpdateInstalling {
    static let supportsCurrentBundle = false
    var supported: Bool { false }

    func install(_ release: ReleaseUpdate, completion: @escaping () -> Void) throws {
        throw CinderError.audio("Install the CLI package manually.")
    }
}
#else
import Sparkle

/// Cinder already collected consent for one release. Keep Sparkle's native
/// download progress, cancellation and error UI without a second install prompt.
@MainActor final class UpdateInstaller: SPUStandardUserDriver, SPUUpdaterDelegate, UpdateInstalling {
    var supported: Bool { Self.supportsCurrentBundle }

    static var supportsCurrentBundle: Bool {
        Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil &&
            Bundle.main.object(forInfoDictionaryKey: "CinderWidgetGroup") == nil
    }

    private var updater: SPUUpdater?
    private var selection: ReleaseUpdate?
    private var finish: (() -> Void)?

    init() { super.init(hostBundle: .main, delegate: nil) }

    func install(_ release: ReleaseUpdate, completion: @escaping () -> Void) throws {
        guard supported, selection == nil, release.archiveSize != nil else { throw URLError(.badServerResponse) }
        selection = release
        finish = completion
        if updater == nil {
            let instance = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
            do { try instance.start() }
            catch { clear(); throw error }
            updater = instance
        }
        updater?.checkForUpdates()
    }

    private func clear() {
        selection = nil
        let completion = finish
        finish = nil
        completion?()
    }

    func feedURLString(for updater: SPUUpdater) -> String? { selection?.feed.absoluteString }

    private func matches(_ item: SUAppcastItem) -> Bool {
        selection?.matches(archive: item.fileURL, size: item.contentLength,
                           version: item.displayVersionString, build: item.versionString) == true
    }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem,
                 updateCheck: SPUUpdateCheck) throws {
        guard matches(item) else { throw URLError(.badServerResponse) }
    }

    // The main window shows the check in progress. Sparkle owns download cancellation.
    override func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {}

    override func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState,
                                  reply: @escaping (SPUUserUpdateChoice) -> Void) {
        reply(matches(appcastItem) ? .install : .dismiss)
    }

    override func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        reply(selection == nil ? .dismiss : .install)
    }

    func updaterShouldRelaunchApplication(_ updater: SPUUpdater) -> Bool { selection != nil }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        clear()
    }
}
#endif
