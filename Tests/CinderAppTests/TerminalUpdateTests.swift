import XCTest
@testable import CinderApp
@testable import CinderCore
import CinderStorage

final class TerminalUpdateTests: XCTestCase {
    @MainActor private final class Installer: UpdateInstalling {
        var supported = true
        var requests: [ReleaseUpdate] = []
        var finish: (() -> Void)?
        func install(_ release: ReleaseUpdate, completion: @escaping () -> Void) throws {
            requests.append(release)
            finish = completion
        }
    }

    private let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    private let release = ReleaseUpdate(version: "1.1.0-beta0", published: .now, tag: "test-1.1.0-beta0-aaaaaaa",
        filename: "Cinder-staging-1.1.0-beta0-aaaaaaa-arm64.dmg", size: 123, digest: nil, build: "101.0.1", archiveSize: 50)

    override func tearDown() {
        try? FileManager.default.removeItem(at: store.directory)
        super.tearDown()
    }

    @MainActor func testCheckOnlyAndManualUpdatesNeverPromptOrLaunch() throws {
        let release = self.release
        var manual = release
        manual.archiveSize = nil
        var text = ""
        let input = TerminalInput(read: { XCTFail("Unexpected prompt"); return nil }, write: { text += $0 })
        try store.saveUpdatePreferences(UpdatePreferences(channel: .stable))
        for status in [ReleaseStatus.available(release), .current, .noRelease, .incompatible] {
            let lookup = UpdateCheck { channel in
                #if arch(x86_64)
                XCTAssertEqual(channel, .beta)
                #else
                XCTAssertEqual(channel, .stable)
                #endif
                return status
            }
            try TerminalUpdate.run(checkOnly: true, store: store, input: input, check: lookup, supported: true) {
                XCTFail("Check-only opened the app")
            }
        }
        XCTAssertTrue(text.contains(release.displayVersion))
        XCTAssertTrue(text.contains("No newer release"))
        XCTAssertTrue(text.contains("No releases on this channel"))
        XCTAssertTrue(text.contains("No disk image"))
        for item in [release, manual] {
            text = ""
            let lookup = UpdateCheck { _ in .available(item) }
            try TerminalUpdate.run(checkOnly: false, store: store, input: input,
                                   check: lookup, supported: item.archiveSize == nil) { XCTFail("Unexpected launch") }
            #if CINDER_CLI_ONLY
            XCTAssertTrue(text.contains("standalone CLI"))
            XCTAssertFalse(text.contains(item.filename))
            #else
            XCTAssertTrue(text.contains("Manual installation"))
            #endif
            XCTAssertTrue(text.contains(item.page.absoluteString))
        }
        let offline = UpdateCheck { _ in throw URLError(.notConnectedToInternet) }
        XCTAssertThrowsError(try TerminalUpdate.run(checkOnly: false, store: store, input: input, check: offline))
        XCTAssertThrowsError(try CinderEntry.terminal(["update", "--yes"]))
        XCTAssertThrowsError(try CinderEntry.terminal(["_update", "install", "{}"]))
    }

    @MainActor func testDecliningOrEndingInputLeavesTheAppClosed() throws {
        let release = self.release
        for answer in ["", "n", "q", nil] {
            var text = ""
            let input = TerminalInput(read: { answer }, write: { text += $0 })
            try TerminalUpdate.run(checkOnly: false, store: store, input: input,
                                   check: UpdateCheck { _ in .available(release) }, supported: true) {
                XCTFail("Unexpected launch")
            }
            XCTAssertTrue(text.contains("Update deferred"))
        }
    }

    @MainActor func testConfirmedColdLaunchRechecksInTheOwnerAndStartsOnlyOnce() throws {
        let release = self.release
        let installer = Installer()
        let model = AppModel(storage: store, updates: UpdateCheck { _ in .available(release) }, terminal: true)
        defer { model.shutdown() }
        model.updateInstaller = installer
        var launches = 0
        var text = ""
        let input = TerminalInput(read: { "yes" }, write: { text += $0 })
        try TerminalUpdate.run(checkOnly: false, store: store, input: input,
                               check: UpdateCheck { _ in .available(release) }, supported: true) {
            launches += 1
            try model.listenForTerminalCommands()
        }
        XCTAssertEqual(launches, 1)
        XCTAssertTrue(text.contains("Update started"))
        XCTAssertEqual(installer.requests, [release])
        XCTAssertTrue(model.installingUpdate)
        installer.finish?()
        let selection = TerminalUpdate.Selection(release, channel: .beta)
        XCTAssertThrowsError(try model.controlBurnIn(.update(.install, selection)))
    }

    @MainActor func testExistingAppStartsPlayingDuringConsent() throws {
        let release = self.release
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        let installer = Installer()
        model.updateInstaller = installer
        try model.listenForTerminalCommands()
        let input = TerminalInput(read: { model.state = .playing; return "yes" }, write: { _ in })
        XCTAssertThrowsError(try TerminalUpdate.run(checkOnly: false, store: store, input: input,
            check: UpdateCheck { _ in .available(release) }, supported: true) { XCTFail("Already open") })
        XCTAssertEqual(model.state, .playing)
        XCTAssertEqual(model.updates.state, .idle)
        XCTAssertTrue(installer.requests.isEmpty)
    }

    @MainActor func testBusyOrChangedSelectionNeverInstallsOrStopsPlayback() async throws {
        try store.saveUpdatePreferences(UpdatePreferences(channel: .beta))
        let release = self.release
        let updates = UpdateCheck { _ in .available(release) }
        let model = AppModel(storage: store, updates: updates, terminal: true)
        defer { model.shutdown() }
        let installer = Installer()
        model.updateInstaller = installer
        let selection = TerminalUpdate.Selection(release, channel: .beta)
        let ready = try TerminalControl(selection.request(.ready))
        let prepare = try TerminalControl(selection.request(.prepare))
        let install = try TerminalControl(selection.request(.install))
        XCTAssertEqual(try model.controlBurnIn(ready), "ready")
        XCTAssertThrowsError(try model.controlBurnIn(install))
        XCTAssertEqual(try model.controlBurnIn(prepare), "checking")
        for state in [PlaybackState.playing, .paused, .preparing, .stopping] {
            model.state = state
            for step in [ready, prepare, install] {
                XCTAssertThrowsError(try model.controlBurnIn(step))
                XCTAssertEqual(model.state, state)
            }
        }
        model.state = .idle
        model.armed = Date()
        XCTAssertThrowsError(try model.controlBurnIn(install))
        XCTAssertNotNil(model.armed)
        model.armed = nil
        XCTAssertThrowsError(try model.controlBurnIn(install))
        _ = try model.controlBurnIn(prepare)
        await updates.check(.beta).value
        XCTAssertThrowsError(try model.controlBurnIn(install))
        var changed = release
        changed.archiveSize = 51
        let different = TerminalUpdate.Selection(changed, channel: .beta)
        _ = try model.controlBurnIn(.update(.prepare, different))
        while updates.state == .checking { await Task.yield() }
        XCTAssertThrowsError(try model.controlBurnIn(.update(.install, different)))
        let wrongChannel = TerminalUpdate.Selection(release, channel: .stable)
        XCTAssertThrowsError(try model.controlBurnIn(.update(.prepare, wrongChannel)))
        XCTAssertTrue(installer.requests.isEmpty)
    }
}
