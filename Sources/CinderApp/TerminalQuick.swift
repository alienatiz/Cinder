import Foundation
import CinderAudio
import CinderCore
import CinderPlatform
import CinderStorage

struct TerminalQuick: Equatable, Codable, Sendable {
    enum Music: Equatable, Codable, Sendable {
        case preset(PresetMusic)
        case track(String)

        var label: String {
            switch self {
            case .preset(let preset): preset.label
            case .track(let path): path
            }
        }
    }

    let deviceID: UInt32
    let uid: String
    let name: String
    let profileID: UUID?
    let gain: Double
    let program: PlaybackProgram
    let music: Music?
    let minutes: Int

    struct Defaults: Codable {
        let outputUID: String
        let gain: Double
        let profile: TerminalEarphones.Choice?
    }

    static func prompt(_ input: TerminalInput, devices: [OutputDevice], store: SettingsStore,
                       owner: String? = nil) throws -> Self {
        let defaults: Defaults
        // The first beta replies with "ready" and keeps its defaults on disk.
        if let owner, owner != "ready" {
            defaults = try JSONDecoder().decode(Defaults.self, from: Data(owner.utf8))
        } else {
            let library = try SessionHistoryStore(directory: store.directory).load().earphones
            defaults = try Defaults(outputUID: store.loadUI()?.outputUID ?? "", gain: store.load().gainDB,
                                    profile: library?.selected.map { .init($0, selectedID: $0.id) })
        }
        let output = try input.output(devices, savedUID: defaults.outputUID)
        let profile = defaults.profile
        let limit = min(GainPolicy.initial, profile?.limit ?? GainPolicy.initial)
        let preferred = min(defaults.gain, limit)
        if let profile { input.write("Earphones  \(profile.name)\n") }
        let gain: Double
        while true {
            let reply = try input.ask("App gain in dB (-60 to \(limit)) [\(preferred)]")
            if let value = reply.isEmpty ? preferred : Double(reply), (GainPolicy.minimum...limit).contains(value) {
                gain = value
                break
            }
            input.write("Enter a gain within the displayed range.\n")
        }
        let programs: [PlaybackProgram] = [.pink, .band, .sweep, .music, .fullCycle]
        let program = try programs[input.choice("Signal", labels: programs.map(\.label))]
        let music = program.usesMusic ? try chooseMusic(input, store: store) : nil
        let minutes: Int
        let minimum = program == .fullCycle ? 60 : PlaybackDuration.minimumMinutes
        while true {
            let reply = try input.ask("Duration in minutes or H:MM (\(minimum) to \(PlaybackDuration.maximumMinutes) minutes)")
            if let value = duration(reply), value >= minimum {
                minutes = value
                break
            }
            input.write("Check the duration. For nine hours enter 540 or 9:00.\n")
        }
        let plan = Self(deviceID: output.id, uid: output.uid, name: output.name, profileID: profile?.id,
                        gain: gain, program: program, music: music, minutes: minutes)
        input.write("\n\(TerminalPicker.singleLine(output.name))  \(output.connectionLabel)  \(GainPolicy.display(gain))\n")
        input.write("\(program.label)  \(Cycle.time(Double(minutes * 60)))\n")
        if let music { input.write(TerminalPicker.singleLine(music.label) + "\n") }
        input.write("Remove earphones and lower the Mac and DAC volume before playback.\n")
        guard ["y", "yes"].contains(try input.ask("Start burn-in? [y/N]").lowercased()) else {
            throw CancellationError()
        }
        return plan
    }

    static func duration(_ text: String) -> Int? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard let first = parts.first, let number = Int(first), number >= 0 else { return nil }
        let value: Int
        switch parts.count {
        case 1: value = number
        case 2:
            guard number <= PlaybackDuration.maximumMinutes / 60, parts[1].count == 2,
                  parts[1].allSatisfy(\.isNumber), let rest = Int(parts[1]), rest < 60 else { return nil }
            value = number * 60 + rest
        default: return nil
        }
        return (PlaybackDuration.minimumMinutes...PlaybackDuration.maximumMinutes).contains(value) ? value : nil
    }

    private static func chooseMusic(_ input: TerminalInput, store: SettingsStore) throws -> Music {
        let presets = PresetMusic.allCases.map(Music.preset)
        let library = try store.savedPlaylist()?.paths ?? []
        let choices = presets + library.map(Music.track)
        let index = try input.choice("Music", labels: choices.map(\.label) + ["Enter a local file path"])
        if index < choices.count { return choices[index] }
        let path = try input.ask("Audio file path (without quotes)")
        guard !path.isEmpty else { throw CancellationError() }
        return .track(URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL.path)
    }

    var request: [String] {
        get throws { ["quick-plan", try JSONEncoder().encode(self).base64EncodedString()] }
    }

    @MainActor func configure(_ model: AppModel) throws {
        try model.checkQuickReadiness()
        guard profileID == model.activeEarphone?.id else {
            throw CinderError.audio("The earphone profile changed. Review the gain in quick setup again.")
        }
        guard let device = try TerminalInput.savedOutput(in: model.devices, uid: uid),
              device.id == deviceID, device.name == name else {
            throw CinderError.deviceChanged
        }
        guard (GainPolicy.minimum...min(GainPolicy.initial, model.maximumAppGain)).contains(gain),
              program.usesMusic == (music != nil) else { throw CinderError.audio("Check the gain and music selection.") }
        if let rate = AudioDevices.details(device).sampleRate, PlaybackRate(device: rate) == nil {
            throw CinderError.audio("Unsupported device rate.")
        }
        var settings = model.settings
        settings.playbackPlan = PlaybackPlan()
        settings.program = program
        settings.hours = try PlaybackDuration.hours(fromMinutes: minutes)
        settings.gainDB = gain
        try settings.validatePlayback()
        switch music {
        case .preset(let preset):
            settings.musicSource = .preset
            settings.musicPreset = preset
        case .track(let path):
            guard path.hasPrefix("/"), !path.utf8.contains(0),
                  (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  let track = MusicInspection.inspect([path]).first, track.issue == nil else {
                throw CinderError.audio("Cannot play the selected audio file.")
            }
            settings.musicSource = .library
            model.music = [path]
            model.musicInspection = [track]
            model.selectedMusic = [path]
        case nil: break
        }
        model.selectedUID = device.uid
        model.refreshOutputInfo()
        model.goalSelected = false
        model.settings = settings
    }
}

// Keep the existing app's unsaved plan and playlist separate from this one run.
struct QuickSessionDefaults {
    let settings: SessionSettings
    let outputUID: String
    let goalSelected: Bool
    let music: [String]
    let inspection: [MusicInspection]
    let selection: Set<String>
}

extension AppModel {
    func checkQuickReadiness() throws {
        guard !isLocked, !musicTransport.busy, historyWritable, error == nil, sessionRecorder == nil,
              quickSessionDefaults == nil else {
            throw CinderError.audio(error ?? historyError ?? "Finish playback or the pending schedule before quick setup.")
        }
    }

    func startQuickSession(_ plan: TerminalQuick) throws {
        let previous = QuickSessionDefaults(settings: settings, outputUID: selectedUID,
                                            goalSelected: goalSelected, music: music,
                                            inspection: musicInspection, selection: selectedMusic)
        try plan.configure(self)
        quickSessionDefaults = previous
        defer { if sessionRecorder == nil { restoreQuickSessionDefaults() } }
        start()
        if !state.locksSettings { throw CinderError.audio(error ?? startIssue ?? "Could not start playback.") }
    }

    func restoreQuickSessionDefaults() {
        guard let previous = quickSessionDefaults else { return }
        quickSessionDefaults = nil
        settings = previous.settings
        goalSelected = previous.goalSelected
        music = previous.music
        musicInspection = previous.inspection
        selectedMusic = previous.selection
        selectedUID = devices.contains { $0.uid == previous.outputUID } ? previous.outputUID : ""
        // The one-off result stays in finishedSession. The restored plan has not started.
        snapshot = AudioSnapshot()
        if state == .completed { state = .idle }
        refreshOutputInfo()
    }
}
