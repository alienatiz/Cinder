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
    }

    deinit { close(descriptor) }
}

struct TerminalPlan {
    let output: String
    let pinnedOutput: OutputDevice?
    let hours: Double
    let program: PlaybackProgram
    let gain: Double?

    init(_ arguments: [String], defaultOutput: () throws -> OutputDevice = {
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
        } else {
            let device = try defaultOutput()
            output = device.name
            pinnedOutput = device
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
        let matches = devices.filter { $0.name == output }
        guard matches.count == 1, let device = matches.first else {
            throw CinderError.audio("Choose a unique output name from Cinder devices.")
        }
        return device
    }

    static func resolve(_ arguments: [String], store: SettingsStore, prompt: TerminalInput?,
                        outputs: () throws -> [OutputDevice] = AudioDevices.outputs) throws -> Self {
        try Self(arguments) {
            let devices = try outputs()
            let savedUID = try store.loadUI()?.outputUID
            if let saved = try TerminalInput.savedOutput(in: devices, uid: savedUID) { return saved }
            guard let prompt else {
                throw CinderError.audio("No saved output is connected. Use cinder set-dac or pass --device NAME.")
            }
            return try prompt.output(devices, savedUID: nil)
        }
    }

    @MainActor func configure(_ model: AppModel) throws {
        guard !model.isLocked, model.historyWritable, model.error == nil else {
            throw CinderError.audio(model.error ?? model.historyError ?? "Cinder is busy.")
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

    static func usage(interactive: Bool) -> String {
        let prefix = interactive ? "" : "cinder "
        #if CINDER_CLI_ONLY
        let entry = interactive ? "exit (leave the prompt)" : "cinder or cinder cli (interactive prompt)"
        let windows = "Window controls require the app package."
        let run = "Run in the foreground. Use another shell for playback controls."
        let update = "check app releases, update CLI packages manually"
        #else
        let entry = interactive ? "exit (leave the prompt)" : "cinder (open the app)\ncinder cli (interactive prompt)"
        let windows = "\(prefix)ui [quick|music|output|settings|theme]\n\(prefix)compact | hide"
        let run = "Run in the foreground. Use cinder ui in another shell to control the same run."
        let update = "review updates or just check the selected channel"
        #endif
        return """
        \(TerminalPrompt.notice)
        \(entry)
        \(windows)
        \(prefix)devices
        \(prefix)set-dac [NAME] (choose with ↑/↓ and Space, or use an exact name)
        \(prefix)set-iem [NAME] (select saved earphones and review linked gain)
        \(prefix)iem (browse profiles and actions with ↑/↓ and Space)
        \(prefix)iem list | iem add [NAME] | iem edit [NAME] | iem delete [NAME]
        \(prefix)iem gain [NAME] (create, link or unlink a gain preset)
        \(prefix)update [--check] (\(update))
        \(prefix)quickset (choose output, gain, signal, music and duration)
        \(prefix)run [--device NAME] --minutes N [--signal pink|band|sweep|music|fullCycle] [--gain DB]
        \(prefix)status | pause | resume | stop
        \(prefix)start --device NAME
        \(prefix)--version

        run uses the saved Cinder output unless you pass --device. If unavailable,
        choose an output in Terminal. Both run and quickset use the selected earphones.
        \(run)
        Press Control-C to stop. Choose 1 to 60000 minutes
        (at least 60 for fullCycle). The default signal is pink. Music uses the
        built-in preset. Gain is limited to -60 through -30 dB and the earphone limit.
        Remove earphones and lower the Mac and DAC volume before playback.
        """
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
        switch args {
        case ["cli"]: TerminalPrompt.run { try terminal($0, fromPrompt: true) }
        case ["--help"], ["-h"], ["help"]: print(usage(interactive: fromPrompt))
        case ["--version"]: print(Identity.displayVersion)
        case ["quickset"]:
            let store = SettingsStore()
            let port = store.directory.appendingPathComponent("Terminal")
            let appReady = try TerminalPort.sendIfRunning(["quick-ready"], directory: port) != nil
            let quick = try TerminalQuick.prompt(TerminalInput(), devices: AudioDevices.outputs(), store: store)
            if appReady {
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
        case ["update"], ["update", "--check"]:
            try TerminalUpdate.run(checkOnly: args.count == 2)
        case ["devices"]:
            for device in try AudioDevices.outputs() {
                print(device.name, device.connectionLabel, separator: "\t")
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
            let interactive = fromPrompt || isatty(STDIN_FILENO) == 1
            let plan = try TerminalPlan.resolve(Array(args.dropFirst()), store: SettingsStore(),
                                                prompt: interactive ? TerminalInput() : nil)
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
        let sources = [SIGINT, SIGTERM, SIGHUP].map { number in
            let previous = signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler {
                if number == SIGHUP && launch.session != nil { return }
                if model.canStop { model.stop() }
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
        print(model.device?.name ?? "", model.settings.selectedProgram.label, Cycle.time(model.sessionDurationSeconds),
              GainPolicy.display(model.settings.gainDB), separator: "  ")
        model.start()
        try follow(model)
    }

    static func follow(_ model: AppModel) throws {
        #if !CINDER_CLI_ONLY
        var requested: TerminalWindow?
        model.presentWindow = { requested = $0 == .hide ? nil : $0 }
        #endif
        var lastState: PlaybackState?
        while model.state.locksSettings {
            #if !CINDER_CLI_ONLY
            // Enter SwiftUI only after the control port has sent its reply.
            if let requested {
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
