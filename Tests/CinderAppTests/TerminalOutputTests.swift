import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp
@testable import CinderPlatform

final class TerminalOutputTests: XCTestCase {
    private let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    private let dac = OutputDevice(id: 0, uid: "dac", name: "USB DAC", transport: 0)

    override func tearDown() {
        try? FileManager.default.removeItem(at: store.directory)
        super.tearDown()
    }

    @MainActor func testUnreadablePreferencesSurviveSetDACAndAutomaticSaves() throws {
        let file = store.directory.appendingPathComponent("swift-ui-v1.json")
        let original = Data(#"{"language":"ko","appearance":"dark","outputUID":"old""#.utf8)
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try original.write(to: file)
        XCTAssertThrowsError(try CinderEntry.setDAC([dac.name], store: store) { [dac] })
        XCTAssertEqual(try Data(contentsOf: file), original)

        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        model.devices = [dac]
        model.selectedUID = ""
        model.error = nil
        let command = TerminalControl.setOutput(.snapshot(dac))
        XCTAssertThrowsError(try model.controlBurnIn(command))
        XCTAssertEqual(model.selectedUID, "")
        model.persistUI()
        XCTAssertEqual(try Data(contentsOf: file), original)

        try FileManager.default.moveItem(at: file, to: file.appendingPathExtension("backup"))
        XCTAssertEqual(try model.controlBurnIn(command), dac.name)
        XCTAssertEqual(try store.loadUI()?.outputUID, dac.uid)
    }

    @MainActor func testClosedSelectionPreservesOtherSettingsAndRequiresExclusiveAccess() throws {
        var ui = UIPreferences(language: "ko", appearance: "dark", needle: true, outputUID: "old", menuBarDisplay: .finish)
        try store.saveUI(ui)
        var text = ""
        let input = TerminalInput(read: { "2" }, write: { text += $0 })
        let duplicate = OutputDevice(id: 2, uid: "other", name: dac.name, transport: 0)
        let devices = [duplicate, dac]
        XCTAssertThrowsError(try CinderEntry.setDAC([dac.name], input: input, store: store) { devices })
        XCTAssertEqual(try store.loadUI(), ui)
        try CinderEntry.setDAC([], input: input, store: store) { devices }
        XCTAssertTrue(text.hasSuffix("Cinder output  #0  USB DAC\n"))
        ui.outputUID = dac.uid
        XCTAssertEqual(try store.loadUI(), ui)
        let owner = try SessionOwner(directory: store.directory)
        try withExtendedLifetime(owner) {
            XCTAssertThrowsError(try CinderEntry.setDAC([dac.name], input: input, store: store) { [dac] })
        }
    }

    @MainActor func testRejectsDisconnectedAndReplacedDevices() throws {
        let other = OutputDevice(id: 1, uid: dac.uid, name: dac.name, transport: 0)
        for current in [[], [other], [dac, other]] {
            var lists = [[dac], current].makeIterator()
            XCTAssertThrowsError(try CinderEntry.setDAC([dac.name], store: store) { lists.next()! })
        }
        XCTAssertNil(try store.loadUI())
        XCTAssertThrowsError(try CinderEntry.terminal(["set-dac", "a", "b"]))
        XCTAssertThrowsError(try CinderEntry.terminal(["_set-output", "0", "dac", dac.name]))
    }

    @MainActor func testSetDACUsesTheOwnersIDAndRejectsAChangeDuringSelection() throws {
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        let local = OutputDevice(id: 97, uid: dac.uid, name: dac.name, transport: 0)
        let remote = OutputDevice(id: 99, uid: dac.uid, name: dac.name, transport: 0)
        let other = OutputDevice(id: 97, uid: "other", name: dac.name, transport: 0)
        model.devices = [other, remote]
        model.selectedUID = other.uid
        try model.listenForTerminalCommands()
        let changed = TerminalInput(read: { model.devices = [local]; return "1" }, write: { _ in })
        XCTAssertThrowsError(try CinderEntry.setDAC([], input: changed, store: store) { [local] })
        XCTAssertNil(try store.loadUI())
        XCTAssertEqual(model.selectedUID, other.uid)

        model.devices = [other, remote]
        try CinderEntry.setDAC([dac.name], store: store) { [local] }
        XCTAssertEqual(model.device, remote)
        XCTAssertEqual(try store.loadUI()?.outputUID, remote.uid)
    }

    @MainActor func testSetDACDoesNotOverwriteASelectionMadeInTheApp() throws {
        let other = OutputDevice(id: 7, uid: "other", name: "Other DAC", transport: 0)
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        model.devices = [dac, other]
        model.selectedUID = dac.uid
        try model.listenForTerminalCommands()
        let input = TerminalInput(read: {
            model.selectOutput(other.uid)
            model.persistUI()
            return ""
        }, write: { _ in })
        XCTAssertThrowsError(try CinderEntry.setDAC([], input: input, store: store) { model.devices })
        XCTAssertEqual(model.selectedUID, other.uid)
        XCTAssertEqual(try store.loadUI()?.outputUID, other.uid)

        try CinderEntry.setDAC([dac.name], store: store) { model.devices }
        XCTAssertEqual(model.selectedUID, dac.uid)
        XCTAssertEqual(try store.loadUI()?.outputUID, dac.uid)
    }

    @MainActor func testSetDACDoesNotOverwriteAnotherTerminalWhenTheAppIsClosed() throws {
        let other = OutputDevice(id: 7, uid: "other", name: "Other DAC", transport: 0)
        let devices = [dac, other]
        let input = TerminalInput(read: {
            do { try CinderEntry.setDAC([other.name], store: self.store) { devices } }
            catch { XCTFail(error.localizedDescription) }
            return "1"
        }, write: { _ in })
        XCTAssertThrowsError(try CinderEntry.setDAC([], input: input, store: store) { devices })
        XCTAssertEqual(try store.loadUI()?.outputUID, other.uid)
    }

    @MainActor func testSetDACFallsBackOnlyWhenTheOwnerLacksOutputOptions() throws {
        let directory = store.directory.appendingPathComponent("Terminal")
        var reply = "busy"
        var requests: [TerminalControl] = []
        let port = try TerminalPort(directory: directory) { command in
            requests.append(command)
            switch command {
            case .outputOptions: throw CinderError.audio(reply)
            case .savedOutput: return self.dac.uid
            case .setOutput(let output, _): return output.name
            default: throw CinderError.deviceChanged
            }
        }
        defer { withExtendedLifetime(port) {} }
        let input = TerminalInput(read: { "" }, write: { _ in })
        XCTAssertThrowsError(try CinderEntry.setDAC([], input: input, store: store) { [dac] })
        XCTAssertEqual(requests, [.outputOptions])
        requests = []
        reply = "Invalid command. See Cinder --help."
        try CinderEntry.setDAC([], input: input, store: store) { [dac] }
        XCTAssertEqual(requests, [.outputOptions, .savedOutput, .setOutput(.snapshot(dac))])
        XCTAssertNil(try store.loadUI())
    }

    @MainActor func testRunningOwnerChecksBusyStateAndIdentityAgainAtCommit() throws {
        let model = AppModel(storage: store, terminal: true)
        defer { model.shutdown() }
        model.devices = [dac]
        model.selectedUID = "old"
        let command = try TerminalControl(["_set-output", "0", dac.uid, dac.name])
        XCTAssertEqual(try model.controlBurnIn(.savedOutput), "old")
        for state in [PlaybackState.preparing, .playing, .pausing, .paused, .stopping] {
            model.state = state
            XCTAssertThrowsError(try model.controlBurnIn(command))
            XCTAssertEqual(model.state, state)
        }
        model.state = .idle
        model.armed = Date()
        XCTAssertThrowsError(try model.controlBurnIn(command))
        model.armed = nil
        XCTAssertThrowsError(try model.controlBurnIn(.setOutput(.init(id: 1, uid: dac.uid, name: dac.name))))
        XCTAssertNil(try store.loadUI())
        XCTAssertEqual(model.selectedUID, "old")
        let settings = model.settings
        XCTAssertEqual(try model.controlBurnIn(command), dac.name)
        XCTAssertEqual(model.selectedUID, dac.uid)
        XCTAssertEqual(try store.loadUI()?.outputUID, dac.uid)
        XCTAssertEqual(model.settings, settings)
    }
}
