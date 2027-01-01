import Foundation
import CinderAudio
import CinderCore
import CinderPlatform
import CinderStorage

struct TerminalQuick: Equatable, Codable, Sendable {
    enum Music: Equatable, Codable, Sendable {
        case preset(PresetMusic)
        case track(String)

        static func labels(for tracks: [String]) -> [String] {
            let files = tracks.map { URL(fileURLWithPath: $0) }
            let names = files.map { TerminalPicker.singleLine($0.lastPathComponent) }
            let groups = Dictionary(grouping: names.indices) { names[$0] }
            var labels = names
            for group in groups.values where group.count > 1 {
                let folders = group.map { files[$0].deletingLastPathComponent().pathComponents.dropFirst() }
                var depth = 1
                while true {
                    let suffixes = folders.map { TerminalPicker.singleLine($0.suffix(depth).joined(separator: "/")) }
                    if Set(suffixes).count == group.count || !folders.contains(where: { $0.count > depth }) {
                        for (index, suffix) in zip(group, suffixes) {
                            labels[index] += "  [\(suffix.isEmpty ? "/" : suffix)]"
                        }
                        break
                    }
                    depth += 1
                }
            }
            return labels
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
    var appSelection: AppSelection?

    struct AppSelection: Codable, Equatable, Sendable {
        let outputUID: String
        let gain: Double
        let profileName: String?
        let gainLimit: Double?
        var fromDisk: Bool?
    }

    struct Defaults: Codable {
        let outputUID: String
        let gain: Double
        let profile: TerminalEarphones.Choice?
        var outputs: [TerminalOutput]? = nil
    }

    static func prompt(_ input: TerminalInput, devices: [OutputDevice], store: SettingsStore,
                       owner: String? = nil, recheck: (() throws -> [OutputDevice])? = nil) throws -> Self {
        let defaults: Defaults
        // The first beta replies with "ready" and keeps its defaults on disk.
        if let owner, owner != "ready" {
            defaults = try JSONDecoder().decode(Defaults.self, from: Data(owner.utf8))
        } else {
            let library = try SessionHistoryStore(directory: store.directory).load().earphones
            defaults = try Defaults(outputUID: store.loadUI()?.outputUID ?? "", gain: store.load().gainDB,
                                    profile: library?.selected.map { .init($0, selectedID: $0.id) })
        }
        input.write("\nQuick setup    q Cancel\n")
        let output = try input.output(devices, savedUID: defaults.outputUID)
        let local = TerminalOutput.snapshot(output)
        let target = try local.forOwner(defaults.outputs)
        let profile = defaults.profile
        let appSelection = owner == "ready" ? nil : AppSelection(
            outputUID: defaults.outputUID, gain: defaults.gain, profileName: profile?.name,
            gainLimit: profile?.limit, fromDisk: owner == nil)
        let limit = min(GainPolicy.initial, profile?.limit ?? GainPolicy.initial)
        let preferred = min(defaults.gain, limit)
        if let profile { input.write("Earphones  \(TerminalPicker.singleLine(profile.name))\n") }
        let gain: Double
        while true {
            let reply = try input.ask("Gain  (-60 to \(GainPolicy.display(limit)))  [\(GainPolicy.display(preferred))]")
            if let value = reply.isEmpty ? preferred : Double(reply), (GainPolicy.minimum...limit).contains(value) {
                gain = value
                break
            }
            input.write("Enter a gain within the displayed range.\n")
        }
        let programs: [PlaybackProgram] = [.pink, .band, .sweep, .music, .fullCycle]
        let program = try programs[input.choice("Signal", labels: programs.map(\.label))]
        let music = program.usesMusic ? try chooseMusic(input, store: store) : nil
        let minutes = try askDuration(input, program: program)
        let plan = Self(deviceID: target.id, uid: target.uid, name: target.name, profileID: profile?.id,
                        gain: gain, program: program, music: music?.source, minutes: minutes, appSelection: appSelection)
        input.write("\nReview burn-in\n")
        input.write("  Output     \(TerminalInput.confirmedName(output, among: devices))  \(output.connectionLabel)\n")
        if let profile { input.write("  Earphones  \(TerminalPicker.singleLine(profile.name))\n") }
        input.write("  Gain       \(GainPolicy.display(gain))\n")
        input.write("  Signal     \(program.label)\n")
        if let music { input.write("  Music      \(TerminalPicker.singleLine(music.label))\n") }
        input.write("  Duration   \(durationLabel(minutes))\n\n")
        input.write("Remove earphones and lower the Mac and DAC volume before playback.\n")
        guard ["y", "yes"].contains(try input.ask("Start burn-in? [y/N]").lowercased()) else {
            throw CancellationError()
        }
        if let recheck { try local.validate(in: recheck()) }
        return plan
    }

    private static func askDuration(_ input: TerminalInput, program: PlaybackProgram) throws -> Int {
        let minimum = program == .fullCycle ? 60 : PlaybackDuration.minimumMinutes
        let range = "\(durationLabel(minimum)) to \(durationLabel(PlaybackDuration.maximumMinutes))"
        input.write("Duration   \(range)\n")
        input.write("  7:30 = 7 h 30 min    7h = 7 hours    90 = 90 minutes\n")
        while true {
            let reply = try input.ask("Duration (H:MM)  ›")
            if let minutes = duration(reply) {
                if minutes >= minimum { return minutes }
                input.write("Full cycle needs at least 1 hour. Enter 1:00 or more.\n")
            } else {
                input.write("Enter a duration from \(range). Use H:MM, for example 7:30.\n")
            }
        }
    }

    private static func durationLabel(_ minutes: Int) -> String {
        let hours = minutes / 60
        let rest = minutes % 60
        if hours == 0 { return "\(rest) min" }
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    static func duration(_ text: String) -> Int? {
        if text.last == "h" || text.last == "H" {
            guard let hours = Int(text.dropLast()), (1...PlaybackDuration.maximumMinutes / 60).contains(hours) else {
                return nil
            }
            return hours * 60
        }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard let first = parts.first, !first.hasPrefix("-"), let number = Int(first) else { return nil }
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

    private static func chooseMusic(_ input: TerminalInput, store: SettingsStore) throws -> (source: Music, label: String) {
        let presets = PresetMusic.allCases
        let library = try store.savedPlaylist()?.paths ?? []
        let labels = presets.map(\.label) + Music.labels(for: library)
        let index = try input.choice("Music", labels: labels + ["Enter a local file path"])
        if index < presets.count { return (.preset(presets[index]), labels[index]) }
        if index < labels.count { return (.track(library[index - presets.count]), labels[index]) }
        let path = try input.ask("Audio file path (without quotes)")
        guard !path.isEmpty else { throw CancellationError() }
        let file = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
        return (.track(file.path), file.lastPathComponent)
    }

    var request: [String] {
        get throws { ["quick-plan", try JSONEncoder().encode(self).base64EncodedString()] }
    }

    @MainActor func configure(_ model: AppModel) throws {
        try model.checkQuickReadiness()
        guard profileID == model.activeEarphone?.id else {
            throw CinderError.audio("The earphone profile changed. Review the gain in quick setup again.")
        }
        if let appSelection {
            // A standalone session takes the settings lock only after confirmation.
            let saved = appSelection.fromDisk == true
            let output = try saved ? model.storage.loadUI()?.outputUID ?? "" : model.selectedUID
            let currentGain = try saved ? model.storage.load().gainDB : model.settings.gainDB
            guard output == appSelection.outputUID, currentGain == appSelection.gain,
                  model.activeEarphone?.name == appSelection.profileName,
                  model.activeEarphone?.maximumGainDB == appSelection.gainLimit else {
                throw CinderError.audio("The output, gain or earphone profile changed. Run quickset again.")
            }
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
    var outputUID: String
    let goalSelected: Bool
    let music: [String]
    let inspection: [MusicInspection]
    let selection: Set<String>
}

extension AppModel {
    func checkPreviousQuickOutput(in available: [OutputDevice]) {
        guard let uid = quickSessionDefaults?.outputUID, !uid.isEmpty else { return }
        let original = devices.first { $0.uid == uid }
        let current = try? TerminalInput.savedOutput(in: available, uid: uid)
        guard original?.matches(current) != true else { return }
        quickSessionDefaults?.outputUID = ""
        saveUI()
    }

    func checkQuickReadiness() throws {
        if let sessionSettingsIssue { throw CinderError.audio(sessionSettingsIssue) }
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
