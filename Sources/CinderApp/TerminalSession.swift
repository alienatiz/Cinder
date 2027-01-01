import AppKit
import Combine
import CinderCore
import CinderPlatform
import CinderStorage

/// Acquire before AppModel loads history. A second owner would mark the live run as interrupted.
final class SessionOwner {
    private let descriptor: Int32

    init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent("session.lock").path
        let fd = open(path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC | O_EXLOCK | O_NONBLOCK, 0o600)
        guard fd >= 0 else {
            if errno == EWOULDBLOCK { throw CinderError.audio("Cinder is already running.") }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        descriptor = fd
        try SessionHistoryWriter.recoverGainEdit(in: directory)
    }

    deinit { close(descriptor) }
}

struct TerminalPlan {
    let output: String
    let pinnedOutput: OutputDevice?
    private let savedOutputUID: String?
    let hours: Double
    let program: PlaybackProgram
    let gain: Double?

    init(_ arguments: [String], defaultOutput: () throws -> (device: OutputDevice, savedUID: String) = {
        throw CinderError.audio("Specify an output with --device NAME.")
    }) throws {
        var options = [String: String]()
        var args = arguments.makeIterator()
        while let key = args.next() {
            guard ["--device", "--minutes", "--signal", "--gain"].contains(key),
                  options[key] == nil, let value = args.next(), !value.hasPrefix("--") else {
                throw CinderError.audio("Invalid or repeated option. See Cinder --help.")
            }
            options[key] = value
        }
        guard let minutes = options["--minutes"].flatMap(Int.init) else {
            throw CinderError.audio("Specify --minutes as a whole number. See cinder --help.")
        }
        hours = try PlaybackDuration.hours(fromMinutes: minutes)
        guard let program = PlaybackProgram(rawValue: options["--signal"] ?? "pink") else {
            throw CinderError.audio("Choose pink, band, sweep, music or fullCycle.")
        }
        self.program = program
        if let value = options["--gain"] {
            guard let db = Double(value), (GainPolicy.minimum...GainPolicy.initial).contains(db) else {
                throw CinderError.audio("Use a terminal gain between -60 and -30 dB.")
            }
            gain = db
        } else {
            gain = nil
        }
        try PlaybackPlan().validatePlayback(customMinutes: minutes, program: program)
        if let name = options["--device"] {
            guard !name.isEmpty else { throw CinderError.audio("Specify a valid output name.") }
            output = name
            pinnedOutput = nil
            savedOutputUID = nil
        } else {
            let (device, savedUID) = try defaultOutput()
            output = device.name
            pinnedOutput = device
            savedOutputUID = savedUID
        }
    }

    func device(in devices: [OutputDevice]) throws -> OutputDevice {
        if let pinnedOutput {
            guard let current = try TerminalInput.savedOutput(in: devices, uid: pinnedOutput.uid),
                  pinnedOutput.matches(current), current.name == output else {
                throw CinderError.deviceChanged
            }
            return current
        }
        return try TerminalInput.namedOutput(output, in: devices)
    }

    static func resolve(_ arguments: [String], store: SettingsStore,
                        prompt: TerminalInput? = isatty(STDIN_FILENO) == 1 ? TerminalInput() : nil,
                        outputs: () throws -> [OutputDevice] = AudioDevices.outputs) throws -> Self {
        try Self(arguments) {
            let devices = try outputs()
            let savedUID = try store.loadUI()?.outputUID ?? ""
            if let saved = try TerminalInput.savedOutput(in: devices, uid: savedUID) { return (saved, savedUID) }
            guard let prompt else {
                throw CinderError.audio("No saved output is connected. Use cinder set-dac or pass --device NAME.")
            }
            return (try prompt.output(devices, savedUID: nil), savedUID)
        }
    }

    @MainActor func configure(_ model: AppModel) throws {
        if let issue = model.sessionSettingsIssue { throw CinderError.audio(issue) }
        guard !model.isLocked, model.historyWritable, model.error == nil else {
            throw CinderError.audio(model.error ?? model.historyError ?? "Cinder is busy.")
        }
        // The output menu runs before the standalone session acquires its lock.
        if let savedOutputUID, try (model.storage.loadUI()?.outputUID ?? "") != savedOutputUID {
            throw CinderError.audio("The saved output changed. Run the command again to review the output.")
        }
        let selected = try device(in: model.devices)
        model.selectedUID = selected.uid
        model.refreshOutputInfo()
        model.goalSelected = false
        model.settings.playbackPlan = PlaybackPlan()
        model.settings.hours = hours
        model.settings.program = program
        model.settings.musicSource = .preset
        model.setGain(gain ?? min(GainPolicy.initial, model.settings.gainDB))
        if let reason = model.startIssue { throw CinderError.audio(reason) }
    }
}

@MainActor final class TerminalHandoff {
    private(set) var window: TerminalWindow?

    func request(_ destination: TerminalWindow) {
        // The terminal can close as soon as the client receives the window reply.
        window = destination == .hide ? nil : destination
    }

    func shouldStop(on signal: Int32) -> Bool {
        signal != SIGHUP || window == nil
    }
}

@MainActor struct InterfaceLaunch {
    let window: TerminalWindow
    var session: AppModel?

    func model() -> AppModel {
        let model = session ?? AppModel()
        model.selectWindow(window)
        return model
    }
}

@main @MainActor enum CinderEntry {
    private(set) static var launch = InterfaceLaunch(window: .main)

    static func usage(interactive: Bool, topic: String = "") -> String {
        let prefix = interactive ? "" : "cinder "
        #if CINDER_CLI_ONLY
        let entry = "cinder or cinder cli (interactive prompt)"
        let windows: [String] = []
        let run = "Run in the foreground. Use another shell for playback controls."
        let update = "check app releases, update CLI packages manually"
        #else
        let entry = "cinder (open the app)\ncinder cli (interactive prompt)"
        let windows = ["ui [quick|music|output|settings|theme]", "compact", "hide"]
        let run = "Run in the foreground. Use cinder ui in another shell to control the same run."
        let update = "review updates or just check the selected channel"
        #endif
        let commands = windows + [
            "devices",
            "set-dac [NAME] (choose an output or use an exact name)",
            "set-iem [NAME] (select saved earphones and review linked gain)",
            "iem (browse profiles and actions)",
            "iem list", "iem add [NAME]", "iem edit [NAME]", "iem delete [NAME]",
            "iem gain [NAME] (create, link or unlink a gain preset)",
            "history (browse burn-in history and actions)",
            "history list (show recorded signal time and earphone links)",
            "history link [NAME] (assign past sessions to earphones)",
            "history unlink [NAME] (remove signal credit and keep the sessions)",
            "update [--check] (\(update))",
            "quickset (choose output, gain, signal, music and duration)",
            "run [--device NAME] --minutes N [--signal pink|band|sweep|music|fullCycle] [--gain DB]",
            "status", "pause", "resume", "stop",
            "start --device NAME (start the open app’s plan at -30 dB or lower)",
            "help [COMMAND]", "--version"
        ]
        var lines = [TerminalPrompt.notice]
        if topic.isEmpty || topic == "cli" {
            if !interactive || topic == "cli" { lines.append(entry) }
            if interactive { lines.append("exit (leave the prompt)") }
            if windows.isEmpty { lines.append("Window controls require the app package.") }
        }
        for command in commands where topic.isEmpty || command == topic || command.hasPrefix(topic + " ") {
            lines.append(prefix + command)
        }
        if topic.isEmpty || ["run", "quickset", "set-dac", "set-iem", "iem"].contains(topic) {
            lines.append("Menus: ↑↓ move, Space selects, Enter confirms, q cancels.")
        }
        if ["history", "history link", "history unlink"].contains(topic) {
            lines.append("↑↓ move, Space toggles a session, a selects or clears all, Enter reviews, q cancels.")
            lines.append("Only recorded signal time counts. Confirm the new total to save.")
        }
        if topic.isEmpty || topic == "run" || topic == "quickset" {
            lines.append("""

            Both run and quickset use the selected earphones.
            \(run)
            Press Control-C to stop. Gain is limited to -60 through -30 dB and the earphone limit.
            Remove earphones and lower the Mac and DAC volume before playback.
            """)
        }
        if topic.isEmpty || topic == "quickset" {
            lines.append("quickset accepts 7:30 for 7 h 30 min, 7h for 7 hours or a number of minutes.")
            lines.append("Full cycle needs at least 1 hour. Review your choices and type y to start.")
        }
        if topic.isEmpty || topic == "run" {
            lines.append("""

            run uses the saved Cinder output unless you pass --device. If unavailable,
            choose an output in Terminal. Choose 1 to 60000 minutes (at least 60 for fullCycle).
            The default signal is pink. Music uses the built-in preset.
            """)
        }
        return lines.count == 1 ? "" : lines.joined(separator: "\n")
    }

    static func help(_ args: [String], interactive: Bool) throws -> String? {
        let topic: [String]
        if args.first == "help" {
            topic = Array(args.dropFirst())
        } else if args.last == "--help" || args.last == "-h" {
            topic = Array(args.dropLast())
        } else {
            return nil
        }
        guard topic.count <= (topic.first == "iem" || topic.first == "history" ? 2 : 1),
              topic.allSatisfy({ !$0.isEmpty && !$0.contains(where: \.isWhitespace) }) else {
            throw CinderError.audio("Use cinder help followed by a command.")
        }
        let result = usage(interactive: interactive, topic: topic.joined(separator: " "))
        guard !result.isEmpty else { throw CinderError.audio("Unknown command. See cinder --help.") }
        return result
    }

    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        #if !CINDER_CLI_ONLY
        let gui = args.isEmpty || ["-psn_", "-NS", "-Apple"].contains { args.first?.hasPrefix($0) == true }
        #endif
        do {
            #if !CINDER_CLI_ONLY
            if gui {
                try openInterface(.main, arguments: ["ui"])
                return
            }
            #endif
            try terminal(args.isEmpty ? ["cli"] : args)
        } catch is CancellationError {
            print("Cancelled.")
        } catch {
            FileHandle.standardError.write(Data(("Cinder: " + error.localizedDescription + "\n").utf8))
            #if !CINDER_CLI_ONLY
            if gui {
                _ = NSApplication.shared
                NSAlert(error: error).runModal()
            }
            #endif
            exit(EXIT_FAILURE)
        }
    }

    static func openInterface(_ destination: TerminalWindow, arguments: [String], fromPrompt: Bool = false) throws {
        #if CINDER_CLI_ONLY
        throw CinderError.audio("Window controls require the Cinder app package.")
        #else
        let directory = SettingsStore().directory
        if try TerminalPort.sendIfRunning(arguments, directory: directory.appendingPathComponent("Terminal")) != nil {
            return
        }
        guard destination != .hide else { throw CinderError.audio("No running Cinder session to hide.") }
        guard !hasOtherInstance else {
            throw CinderError.audio("A running Cinder instance is not accepting window commands.")
        }
        if fromPrompt {
            // A cold GUI owns its own event loop. Leave the prompt available for controls.
            let app = Process()
            app.executableURL = Bundle.main.executableURL
            app.arguments = arguments
            app.standardInput = FileHandle.nullDevice
            try app.run()
            return
        }
        let owner = try SessionOwner(directory: directory)
        launch = InterfaceLaunch(window: destination)
        withExtendedLifetime(owner) { CinderApp.main() }
        #endif
    }

    private static var hasOtherInstance: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: Identity.bundleID)
            .contains { $0.processIdentifier != getpid() }
    }

    static func terminal(_ args: [String], fromPrompt: Bool = false) throws {
        if let text = try help(args, interactive: fromPrompt) {
            print(text)
            return
        }
        switch args {
        case ["cli"]: TerminalPrompt.run { try terminal($0, fromPrompt: true) }
        case ["--version"]: print(Identity.displayVersion)
        case ["quickset"]:
            let store = SettingsStore()
            let port = store.directory.appendingPathComponent("Terminal")
            let owner = try TerminalPort.sendIfRunning(["quick-ready"], directory: port)
            let quick = try TerminalQuick.prompt(TerminalInput(), devices: AudioDevices.outputs(), store: store,
                                                 owner: owner, recheck: AudioDevices.outputs)
            if owner != nil {
                print(try TerminalPort.send(quick.request, directory: port))
            } else {
                try standalone { try quick.configure($0) }
            }
        case let args where args.first == "set-dac":
            try setDAC(Array(args.dropFirst()))
        case let args where args.first == "set-iem":
            try setIEM(Array(args.dropFirst()))
        case let args where args.first == "iem":
            try manageIEM(Array(args.dropFirst()))
        case let args where args.first == "history":
            try manageHistory(Array(args.dropFirst()))
        case ["update"], ["update", "--check"]:
            try TerminalUpdate.run(checkOnly: args.count == 2)
        case ["devices"]:
            for row in try TerminalInput.outputLabels(AudioDevices.outputs(), forMenu: false) {
                print(row)
            }
        default:
            guard args.first == "run" else {
                guard args.first != "quick-plan", args.first != "quick-ready" else { throw CinderError.audio("Use quickset to confirm playback.") }
                guard args.first?.hasPrefix("_") != true else { throw CinderError.audio("Invalid command.") }
                if case let .window(destination) = try TerminalControl(args) {
                    try openInterface(destination, arguments: args, fromPrompt: fromPrompt)
                    return
                }
                let directory = SettingsStore().directory.appendingPathComponent("Terminal")
                print(try TerminalPort.send(args, directory: directory))
                return
            }
            let plan = try TerminalPlan.resolve(Array(args.dropFirst()), store: SettingsStore())
            try standalone { try plan.configure($0) }
        }
    }

    // Only the running session may edit its preferences. Never hold the lock while prompting.
    static func preferenceRequest(_ args: [String], store: SettingsStore,
                                  whenClosed: () throws -> String) throws -> String {
        let port = store.directory.appendingPathComponent("Terminal")
        if let reply = try TerminalPort.sendIfRunning(args, directory: port) { return reply }
        guard store.directory != SettingsStore().directory || !hasOtherInstance else {
            throw CinderError.audio("The running Cinder app cannot accept this command.")
        }
        let owner = try SessionOwner(directory: store.directory)
        return try withExtendedLifetime(owner, whenClosed)
    }

    private static func standalone(configure: (AppModel) throws -> Void) throws {
        // Older GUI builds do not take the shared history lock.
        guard !hasOtherInstance else {
            throw CinderError.audio("Cinder is already open. Finish its session before running standalone.")
        }
        let owner = try SessionOwner(directory: SettingsStore().directory)
        defer { withExtendedLifetime(owner) {} }
        let model = AppModel(terminal: true)
        defer { model.shutdown() }
        try configure(model)
        try model.listenForTerminalCommands()
        let handoff = TerminalHandoff()
        let sources = [SIGINT, SIGTERM, SIGHUP].map { number in
            let previous = signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler {
                if handoff.shouldStop(on: number), model.canStop { model.stop() }
            }
            source.resume()
            return (number, source, previous)
        }
        defer {
            for (number, source, previous) in sources {
                source.cancel()
                signal(number, previous)
            }
        }
        if let profile = model.activeEarphone { print("Earphones  " + profile.name) }
        print(TerminalPicker.singleLine(model.device?.name ?? ""), model.settings.selectedProgram.label,
              Cycle.time(model.sessionDurationSeconds),
              GainPolicy.display(model.settings.gainDB), separator: "  ")
        model.start()
        try follow(model, handoff: handoff)
    }

    private static func follow(_ model: AppModel, handoff: TerminalHandoff) throws {
        #if !CINDER_CLI_ONLY
        model.presentWindow = handoff.request
        #endif
        var lastState: PlaybackState?
        while model.state.locksSettings {
            #if !CINDER_CLI_ONLY
            // Enter SwiftUI only after the control port has sent its reply.
            if let requested = handoff.window {
                launch = InterfaceLaunch(window: requested, session: model)
                model.presentWindow = nil
                signal(SIGPIPE, SIG_IGN)
                let completion = model.$state.first { !$0.locksSettings }.sink { _ in
                    // Let the current playback transition finish writing the session record.
                    DispatchQueue.main.async {
                        do {
                            try report(model)
                            NSApp.terminate(nil)
                        } catch {
                            model.shutdown()
                            FileHandle.standardError.write(Data(("Cinder: " + error.localizedDescription + "\n").utf8))
                            exit(EXIT_FAILURE)
                        }
                    }
                }
                withExtendedLifetime(completion) { CinderApp.main() }
                return
            }
            #endif
            if lastState != model.state {
                print(model.state.rawValue)
                lastState = model.state
            }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        }
        try report(model)
    }

    private static func report(_ model: AppModel) throws {
        if let error = model.error { throw CinderError.audio(error) }
        print(model.state == .completed ? "completed" : "stopped", Cycle.time(model.snapshot.elapsed))
    }
}
