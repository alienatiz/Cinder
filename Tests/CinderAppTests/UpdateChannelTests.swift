import XCTest
@testable import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class UpdateChannelTests: XCTestCase {
    @MainActor private final class Installer: UpdateInstalling {
        var supported = true
        var requests = 0
        var fail = false
        var finish: (() -> Void)?
        func install(_ release: ReleaseUpdate, completion: @escaping () -> Void) throws {
            requests += 1
            if fail { throw URLError(.badServerResponse) }
            finish = completion
        }
    }

    private func availableUpdate() -> ReleaseUpdate {
        ReleaseUpdate(version: "1.1.0-beta0", published: .now, tag: "test-1.1.0-beta0-aaaaaaa",
                      filename: "Cinder-staging-1.1.0-beta0-aaaaaaa-arm64.dmg", size: 123, digest: nil,
                      build: "101.0.1", archiveSize: 50)
    }

    @MainActor func testInstallRequiresIdleAndOneCurrentExplicitRequest() async throws {
        let release = availableUpdate()
        let updates = UpdateCheck { _ in .available(release) }
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        try store.saveUpdatePreferences(UpdatePreferences(channel: .beta))
        let model = AppModel(storage: store, updates: updates)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        let installer = Installer()
        model.updateInstaller = installer
        model.installUpdate(release)
        await updates.check(.beta).value
        for state in [PlaybackState.playing, .paused, .preparing, .stopping] {
            model.state = state
            model.installUpdate(release)
        }
        model.state = .idle
        model.armed = Date().addingTimeInterval(120)
        model.installUpdate(release)
        model.armed = nil
        model.devices = [OutputDevice(id: 0, uid: "test", name: "DAC", transport: 0)]
        model.selectedUID = "test"
        model.checkOutput()
        XCTAssertTrue(model.checkingOutput)
        model.installUpdate(release)
        model.stop()
        installer.supported = false
        model.installUpdate(release)
        installer.supported = true
        XCTAssertEqual(installer.requests, 0)
        model.installUpdate(release)
        model.installUpdate(release)
        XCTAssertEqual(installer.requests, 1)
        XCTAssertTrue(model.isLocked)
        model.selectUpdateChannel(.stable)
        XCTAssertEqual(model.updateChannel, .beta)
        installer.finish?()
        XCTAssertFalse(model.isLocked)
        installer.fail = true
        model.installUpdate(release)
        XCTAssertNotNil(model.error)
        XCTAssertFalse(model.isLocked)
    }

    #if CINDER_CLI_ONLY
    @MainActor func testStandaloneCLIHasNoAppInstaller() {
        XCTAssertFalse(UpdateInstaller.supportsCurrentBundle)
    }
    #else
    @MainActor func testSparkleDelegateHooksAreVisibleToObjectiveC() {
        let driver = UpdateInstaller()
        for hook in ["feedURLStringForUpdater:", "updater:shouldProceedWithUpdate:updateCheck:error:",
                     "updaterShouldRelaunchApplication:", "updater:didFinishUpdateCycleForUpdateCheck:error:"] {
            XCTAssertTrue(driver.responds(to: NSSelectorFromString(hook)), hook)
        }
    }
    #endif

    @MainActor func testLaunchOffersOnceAndLaterPreservesManualInstall() async throws {
        let release = availableUpdate()
        let updates = UpdateCheck { channel in channel == .beta ? .available(release) : .noRelease }
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        try store.saveUpdatePreferences(UpdatePreferences(channel: .beta))
        let model = AppModel(storage: store, updates: updates)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        let installer = Installer()
        model.updateInstaller = installer
        let task = updates.checkAtLaunch(.beta)
        XCTAssertNil(updates.checkAtLaunch(.beta))
        await task?.value
        XCTAssertTrue(updates.showingLaunchOffer)
        XCTAssertEqual(updates.transfer, .idle)
        updates.showingLaunchOffer = false
        XCTAssertNil(updates.checkAtLaunch(.beta))
        XCTAssertEqual(updates.available, release)
        XCTAssertEqual(installer.requests, 0)
        model.installUpdate(release)
        XCTAssertEqual(installer.requests, 1)
        installer.finish?()
        model.selectUpdateChannel(.stable)
        XCTAssertNil(updates.available)
        await updates.check(.stable).value
        XCTAssertFalse(updates.showingLaunchOffer)
        model.installUpdate(release)
        XCTAssertEqual(installer.requests, 1)
    }

    @MainActor func testLaunchQuietWhenCurrentOfflineOrSuperseded() async {
        for status in [ReleaseStatus.current, .incompatible, .noRelease] {
            let updates = UpdateCheck { _ in status }
            await updates.checkAtLaunch(.beta)?.value
            XCTAssertFalse(updates.showingLaunchOffer)
        }
        let offline = UpdateCheck { _ in throw URLError(.notConnectedToInternet) }
        await offline.checkAtLaunch(.beta)?.value
        XCTAssertFalse(offline.showingLaunchOffer)
        let release = availableUpdate()
        let replaced = UpdateCheck { _ in .available(release) }
        let first = replaced.checkAtLaunch(.beta)
        replaced.reset()
        await first?.value
        await replaced.check(.beta).value
        XCTAssertFalse(replaced.showingLaunchOffer)
    }

    @MainActor func testPreviousRequestCannotOverwriteNewChannelOrFailure() async {
        let updates = UpdateCheck { channel in channel == .beta ? .current : .noRelease }
        let first = updates.check(.beta)
        updates.reset()
        let second = updates.check(.stable)
        await second.value
        await first.value
        XCTAssertEqual(updates.state, .result(.noRelease))
        let failed = UpdateCheck { _ in throw URLError(.notConnectedToInternet) }
        await failed.check(.beta).value
        XCTAssertEqual(failed.state, .failed)
        failed.reset()
        XCTAssertEqual(failed.state, .idle)
    }

    @MainActor func testStableChoiceSurvivesRelaunchWithoutRelabelingOrStartingApp() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SettingsStore(directory: root)
        let model = AppModel(storage: store)
        let installedChannel = Identity.releaseChannel, installedVersion = Identity.version
        XCTAssertEqual(model.updateChannel, .installedDefault)
        model.selectUpdateChannel(.beta)
        model.selectUpdateChannel(.stable)
        XCTAssertEqual(try store.loadUpdatePreferences().channel, .stable)
        model.shutdown()
        let restored = AppModel(storage: store)
        defer { restored.shutdown() }
        XCTAssertEqual(restored.updateChannel, .stable)
        XCTAssertEqual(Identity.releaseChannel, installedChannel)
        XCTAssertEqual(Identity.version, installedVersion)
        XCTAssertEqual(restored.state, .idle)
        XCTAssertNil(restored.armed)
        XCTAssertNil(restored.planRun)
        restored.selectUpdateChannel(.beta)
        XCTAssertEqual(try store.loadUpdatePreferences().channel, .beta)
    }

    @MainActor func testChannelChangeDoesNotAlterPlaybackScheduleOrUnsavedSettings() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = SettingsStore(directory: root)
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: root) }
        model.settings.hours = 8.5; model.settings.gainDB = -55
        model.settings.playbackPlan = PlaybackPlan(mode: .split40, sessionMinutes: 180, restMinutes: 30)
        var run = try PlaybackPlanRun(plan: model.settings.selectedPlan, customMinutes: 510, program: .fullCycle)
        run.finishSession(at: Date())
        model.planRun = run; model.armed = run.nextStart
        model.selectedUID = "unchanged-device"
        let settings = model.settings
        // Exercise control states without starting real audio or a scheduler.
        for state in [PlaybackState.idle, .preparing, .playing, .paused, .completed] {
            model.state = state
            for channel in [UpdateChannel.stable, .beta] {
                model.selectUpdateChannel(channel)
                XCTAssertEqual(model.updateChannel, channel)
                XCTAssertEqual(model.state, state)
                XCTAssertEqual(model.settings, settings)
                XCTAssertEqual(model.planRun, run)
                XCTAssertEqual(model.armed, run.nextStart)
                XCTAssertEqual(model.selectedUID, "unchanged-device")
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("swift-session-v1.json").path))
    }

    @MainActor func testFailedSaveKeepsPreviousChannelAndReportsError() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = SettingsStore(directory: root)
        try store.saveUpdatePreferences(UpdatePreferences(channel: .stable))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: root) }
        model.language = "en"; model.error = nil
        let file = root.appendingPathComponent("swift-updates-v1.json")
        try FileManager.default.removeItem(at: file)
        // An existing directory blocks an atomic file replacement on every host.
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        model.selectUpdateChannel(.beta)
        XCTAssertEqual(model.updateChannel, .stable)
        XCTAssertEqual(model.error, "Update channel could not be saved. Your previous choice is unchanged.")
        XCTAssertEqual(model.state, .idle)
    }
}
