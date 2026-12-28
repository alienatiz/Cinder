import AppKit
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
    let hours: Double
    let program: PlaybackProgram
    let gain: Double?

    init(_ arguments: [String]) throws {
        var options = [String: String]()
        var args = arguments.makeIterator()
        while let key = args.next() {
            guard ["--device", "--minutes", "--signal", "--gain"].contains(key),
                  options[key] == nil, let value = args.next(), !value.hasPrefix("--") else {
                throw CinderError.audio("Invalid or repeated option. See Cinder --help.")
            }
            options[key] = value
        }
        guard let output = options["--device"], !output.isEmpty,
              let minutes = options["--minutes"].flatMap(Int.init) else {
            throw CinderError.audio("Specify --device and --minutes. Use Cinder devices to list outputs.")
        }
        self.output = output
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
    }

    func device(in devices: [OutputDevice]) throws -> OutputDevice {
        let matches = devices.filter { $0.name == output }
        guard matches.count == 1, let device = matches.first else {
            throw CinderError.audio("Choose a unique output name from Cinder devices.")
        }
        return device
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

@main @MainActor enum CinderEntry {
    static var initialWindow = TerminalWindow.main

    static let usage = """
    Cinder ui [quick|music|output|settings|theme]
    Cinder compact | hide
    Cinder devices
    Cinder run --device NAME --minutes N [--signal pink|band|sweep|music|fullCycle] [--gain DB]
    Cinder status | pause | resume | stop
    Cinder start --device NAME
    Cinder --version

    Run in the foreground. Press Control-C to stop. Choose 1 to 60000 minutes
    (at least 60 for fullCycle). The default signal is pink. Music uses the
    built-in preset. Gain is limited to -60 through -30 dB and the earphone limit.
    Remove earphones and lower the Mac and DAC volume before playback.
    """

    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        let gui = args.isEmpty || ["-psn_", "-NS", "-Apple"].contains { args.first?.hasPrefix($0) == true }
        do {
            if gui {
                try openInterface(.main, arguments: ["ui"])
            } else {
                try terminal(args)
            }
        } catch {
            FileHandle.standardError.write(Data(("Cinder: " + error.localizedDescription + "\n").utf8))
            if gui {
                _ = NSApplication.shared
                NSAlert(error: error).runModal()
            }
            exit(EXIT_FAILURE)
        }
    }

    static func openInterface(_ destination: TerminalWindow, arguments: [String]) throws {
        let directory = SettingsStore().directory
        if try TerminalPort.sendIfRunning(arguments, directory: directory.appendingPathComponent("Terminal")) != nil {
            return
        }
        guard destination != .hide else { throw CinderError.audio("No running Cinder session to hide.") }
        guard !hasOtherInstance else {
            throw CinderError.audio("A running Cinder instance is not accepting window commands.")
        }
        let owner = try SessionOwner(directory: directory)
        initialWindow = destination
        withExtendedLifetime(owner) { CinderApp.main() }
    }

    private static var hasOtherInstance: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: Identity.bundleID)
            .contains { $0.processIdentifier != getpid() }
    }

    static func terminal(_ args: [String]) throws {
        switch args {
        case ["--help"], ["-h"], ["help"]: print(usage)
        case ["--version"]: print(Identity.displayVersion)
        case ["devices"]:
            for device in try AudioDevices.outputs() {
                print(device.name, device.connectionLabel, separator: "\t")
            }
        default:
            guard args.first == "run" else {
                if case let .window(destination) = try TerminalControl(args) {
                    try openInterface(destination, arguments: args)
                    return
                }
                let directory = SettingsStore().directory.appendingPathComponent("Terminal")
                print(try TerminalPort.send(args, directory: directory))
                return
            }
            let plan = try TerminalPlan(Array(args.dropFirst()))
            // Older GUI builds do not take the shared history lock.
            guard !hasOtherInstance else {
                throw CinderError.audio("Cinder is already open. Finish its session before running standalone.")
            }
            let owner = try SessionOwner(directory: SettingsStore().directory)
            try withExtendedLifetime(owner) { try run(plan) }
        }
    }

    static func run(_ plan: TerminalPlan) throws {
        let model = AppModel(terminal: true)
        defer { model.shutdown() }
        try plan.configure(model)
        try model.listenForTerminalCommands()
        let sources = [SIGINT, SIGTERM, SIGHUP].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { if model.canStop { model.stop() } }
            source.resume()
            return source
        }
        defer { for source in sources { source.cancel() } }
        print(plan.output, plan.program.label, Cycle.time(model.sessionDurationSeconds),
              GainPolicy.display(model.settings.gainDB), separator: "  ")
        model.start()
        var lastState: PlaybackState?
        while model.state.locksSettings {
            if lastState != model.state {
                print(model.state.rawValue)
                lastState = model.state
            }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        }
        if let error = model.error { throw CinderError.audio(error) }
        print(model.state == .completed ? "completed" : "stopped", Cycle.time(model.snapshot.elapsed))
    }
}
