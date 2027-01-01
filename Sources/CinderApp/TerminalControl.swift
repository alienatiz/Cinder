import CinderCore
import Foundation

enum TerminalWindow: String, Sendable {
    case main, quick, music, output, settings, theme, compact, hide

    var tab: Int? {
        switch self {
        case .quick: 0
        case .music: 1
        case .output: 2
        case .settings, .theme: 3
        case .main, .compact, .hide: nil
        }
    }
}

enum TerminalControl: Equatable, Sendable {
    case status, pause, resume, stop, start(String), window(TerminalWindow)
    case quickReady, quick(TerminalQuick)
    case savedOutput, outputOptions, setOutput(TerminalOutput, expectedUID: String? = nil)
    case earphones(TerminalEarphones)
    case history(TerminalHistory)
    case update(TerminalUpdate.Action, TerminalUpdate.Selection)

    init(_ args: [String]) throws {
        switch args {
        case ["ui"]: self = .window(.main)
        case ["compact"]: self = .window(.compact)
        case ["hide"]: self = .window(.hide)
        case let args where args.count == 2 && args[0] == "ui":
            guard let destination = TerminalWindow(rawValue: args[1]), destination.tab != nil else {
                throw CinderError.audio("Choose quick, music, output, settings or theme.")
            }
            self = .window(destination)
        case ["_saved-output"]: self = .savedOutput
        case let args where args.count == 2 && args[0] == "_history":
            self = .history(try JSONDecoder().decode(TerminalHistory.self, from: Data(args[1].utf8)))
        case ["_saved-output", "devices"]: self = .outputOptions
        case let args where (4...5).contains(args.count) && args[0] == "_set-output":
            guard let id = UInt32(args[1]), !args[2].isEmpty, !args[3].isEmpty else { throw CinderError.deviceChanged }
            self = .setOutput(TerminalOutput(id: id, uid: args[2], name: args[3]),
                              expectedUID: args.count == 5 ? args[4] : nil)
        case let args where args.count == 2 && args[0] == "_earphones":
            self = .earphones(try JSONDecoder().decode(TerminalEarphones.self, from: Data(args[1].utf8)))
        case let args where args.count == 3 && args[0] == "_update":
            guard let action = TerminalUpdate.Action(rawValue: args[1]) else {
                throw CinderError.audio("Invalid update request.")
            }
            self = .update(action, try JSONDecoder().decode(TerminalUpdate.Selection.self, from: Data(args[2].utf8)))
        case ["quick-ready"]: self = .quickReady
        case let args where args.count == 2 && args[0] == "quick-plan":
            guard let data = Data(base64Encoded: args[1]) else { throw CinderError.audio("Invalid quick setup.") }
            self = .quick(try JSONDecoder().decode(TerminalQuick.self, from: data))
        case ["status"]: self = .status
        case ["pause"]: self = .pause
        case ["resume"]: self = .resume
        case ["stop"]: self = .stop
        default:
            guard args.count == 3, args[0] == "start", args[1] == "--device", !args[2].isEmpty else {
                throw CinderError.audio("Invalid command. See Cinder --help.")
            }
            self = .start(args[2])
        }
    }
}

extension AppModel {
    func selectWindow(_ destination: TerminalWindow) {
        guard let tab = destination.tab else { return }
        editingTheme = destination == .theme
        if self.tab != tab { self.tab = tab }
        if destination == .music { musicAdvanced = false }
    }

    func requireIdleForPreferences() throws {
        guard !isLocked, !musicTransport.busy, sessionRecorder == nil, quickSessionDefaults == nil else {
            throw CinderError.audio("Wait for playback, checks and scheduled sessions to finish before changing settings.")
        }
    }

    func controlBurnIn(_ command: TerminalControl) throws -> String {
        switch command {
        case .window(let destination):
            guard let presentWindow else { throw CinderError.audio("Cinder windows are not available yet.") }
            presentWindow(destination)
            return destination.rawValue
        case .savedOutput:
            try requireIdleForPreferences()
            return selectedUID
        case .outputOptions:
            try requireIdleForPreferences()
            let options = TerminalOutput.Options(uid: selectedUID, outputs: devices.map(TerminalOutput.snapshot),
                                                 checksSelection: true)
            return String(decoding: try JSONEncoder().encode(options), as: UTF8.self)
        case .setOutput(let output, let expectedUID):
            try requireIdleForPreferences()
            try TerminalOutput.checkSelection(selectedUID, expected: expectedUID)
            try output.validate(in: devices)
            try persistUI(outputUID: output.uid)
            selectedUID = output.uid
            refreshOutputInfo()
            return output.name
        case .earphones(let request):
            try requireIdleForPreferences()
            guard canChangeEarphones else { throw CinderError.audio(historyError ?? "Earphones unavailable.") }
            return try request.perform(store: storage, model: self)
        case .history(let request):
            return try request.perform(store: storage, model: self)
        case .update(let action, let selection):
            return try handleTerminalUpdate(action, selection: selection)
        case .status: break
        case .quickReady:
            try checkQuickReadiness()
            let defaults = TerminalQuick.Defaults(outputUID: selectedUID, gain: settings.gainDB,
                                                  profile: activeEarphone.map { .init($0, selectedID: $0.id) },
                                                  outputs: devices.map(TerminalOutput.snapshot))
            return String(decoding: try JSONEncoder().encode(defaults), as: UTF8.self)
        case .quick(let plan):
            try startQuickSession(plan)
        case let .start(name):
            guard canStart, !musicTransport.busy, error == nil, historyWritable else {
                throw CinderError.audio(startIssue ?? error ?? historyError ?? "Cinder is busy.")
            }
            guard device?.name == name, try TerminalInput.namedOutput(name, in: devices).uid == selectedUID else {
                throw CinderError.audio("Confirm the selected output in Cinder and use its exact name.")
            }
            guard settings.gainDB <= GainPolicy.initial else {
                throw CinderError.audio("Lower the app gain to -30 dB or less before starting from Terminal.")
            }
            start()
        case .pause, .resume:
            guard command == .pause ? state == .playing : state == .paused else {
                throw CinderError.audio("Cannot change playback in this state.")
            }
            togglePause()
        case .stop:
            guard state.locksSettings || planRun?.nextStart != nil,
                  canStop, !checkingOutput, !musicTransport.active else {
                throw CinderError.audio("No active burn-in to stop.")
            }
            stop()
        }
        if command != .status, state == .failed, let error { throw CinderError.audio(error) }
        if installingUpdate { return "updating" }
        if musicTransport.active { return "music" }
        if checkingOutput { return "output check" }
        if armed != nil { return planRun?.nextStart == nil ? "scheduled" : "resting" }
        let phase = state == .completed && planRun?.phase == .cancelled ? "idle" : state.rawValue
        let output = device.map { TerminalPicker.singleLine($0.name) } ?? "no output"
        return "\(phase)  \(Cycle.time(snapshot.elapsed)) / \(Cycle.time(sessionDurationSeconds))  " +
            "\(settings.selectedProgram.label)  \(GainPolicy.display(settings.gainDB))  \(output)"
    }
}

/// A fresh local port is published only to this user's session owner directory.
/// Messages run on the main run loop, independently of audio rendering.
@MainActor final class TerminalPort {
    // Remote ports can be shared by callers in this process. Overlapping
    // sends can lose a reply even after the owner has handled the command.
    private nonisolated static let sendLock = NSLock()
    private let file: URL
    private var port: CFMessagePort?
    private let handler: (TerminalControl) throws -> String

    init(directory: URL, handler: @escaping (TerminalControl) throws -> String) throws {
        self.handler = handler
        file = directory.appendingPathComponent("control")
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
        let attributes = try files.attributesOfItem(atPath: directory.path)
        guard attributes[.type] as? FileAttributeType == .typeDirectory,
              attributes[.ownerAccountID] as? UInt32 == geteuid(),
              let mode = attributes[.posixPermissions] as? Int, mode & 0o077 == 0 else {
            throw CinderError.audio("The terminal control directory must be private to this account.")
        }
        let name = "local.chu.cinder." + UUID().uuidString
        var context = CFMessagePortContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        guard let local = CFMessagePortCreateLocal(nil, name as CFString, { _, _, data, info in
            guard let info, let data, CFDataGetLength(data) <= 4096 else { return nil }
            let server = Unmanaged<TerminalPort>.fromOpaque(info).takeUnretainedValue()
            let request = data as Data
            let result: String = MainActor.assumeIsolated {
                do {
                    let args = try JSONDecoder().decode([String].self, from: request)
                    return "OK " + (try server.handler(TerminalControl(args)))
                } catch {
                    return "ERR " + error.localizedDescription
                }
            }
            return Unmanaged.passRetained(Data(result.utf8) as CFData)
        }, &context, nil), let source = CFMessagePortCreateRunLoopSource(nil, local, 0) else {
            throw CinderError.audio("Cannot create the local control port.")
        }
        do {
            try Data(name.utf8).write(to: file, options: .atomic)
        } catch {
            CFMessagePortInvalidate(local)
            throw error
        }
        port = local
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    isolated deinit {
        if let port {
            CFMessagePortInvalidate(port)
            try? FileManager.default.removeItem(at: file)
        }
    }

    nonisolated static func send(_ args: [String], directory: URL) throws -> String {
        guard let result = try sendIfRunning(args, directory: directory) else {
            throw CinderError.audio("No running Cinder session with terminal support.")
        }
        return result
    }

    nonisolated static func sendIfRunning(_ args: [String], directory: URL) throws -> String? {
        _ = try TerminalControl(args)
        sendLock.lock()
        defer { sendLock.unlock() }
        let file = directory.appendingPathComponent("control")
        guard let name = try? String(contentsOf: file, encoding: .utf8),
              name.hasPrefix("local.chu.cinder."),
              let remote = CFMessagePortCreateRemote(nil, name as CFString) else { return nil }
        var reply: Unmanaged<CFData>?
        let data = try JSONEncoder().encode(args)
        guard data.count <= 4096, CFMessagePortSendRequest(remote, 1, data as CFData, 1, 3,
                CFRunLoopMode.defaultMode.rawValue, &reply) == kCFMessagePortSuccess,
              let response = reply?.takeRetainedValue() else {
            throw CinderError.audio("No reply from Cinder. Check status before retrying.")
        }
        let text = String(decoding: response as Data, as: UTF8.self)
        guard text.hasPrefix("OK ") else { throw CinderError.audio(String(text.dropFirst(4))) }
        return String(text.dropFirst(3))
    }
}

extension AppModel {
    func listenForTerminalCommands() throws {
        guard terminalPort == nil else { return }
        terminalPort = try TerminalPort(directory: storage.directory.appendingPathComponent("Terminal")) { [weak self] command in
            guard let self else { throw CinderError.audio("Cinder is closing.") }
            return try self.controlBurnIn(command)
        }
    }
}
