import SwiftUI
import AppKit
import CinderCore
import CinderAudio
import CinderPlatform
import CinderStorage

@MainActor final class AppModel: ObservableObject {
    @Published var settings = SessionSettings()
    @Published var state: PlaybackState = .idle {
        didSet {
            if oldValue.locksSettings && !state.locksSettings && sessionRecorder == nil {
                restoreQuickSessionDefaults()
            }
            if state.locksSettings && prefersMusicControls { prefersMusicControls = false }
            if !state.locksSettings && boost.band != .off { boost = BandBoost() }
            if state != .playing { resetSpectrum() }
            widgetPublisher?.changed(self)
        }
    }
    @Published private(set) var boost = BandBoost()
    @Published var goalSelected = false
    @Published var planRun: PlaybackPlanRun?
    var widgetPublisher: WidgetPublisher?
    let playbackDisplay = PlaybackDisplay()
    let spectrumDisplay = SpectrumDisplay()
    @Published var showsSpectrum = false {
        didSet { if !showsSpectrum { resetSpectrum() } }
    }
    var snapshot: AudioSnapshot {
        get { playbackDisplay.snapshot }
        set { playbackDisplay.update(newValue) }
    }
    @Published private(set) var systemOutput: SystemOutput?
    @Published var devices: [OutputDevice] = []
    @Published var selectedUID = "" {
        didSet {
            if selectedUID != oldValue {
                compatibility = false
                restoreRate()
                if playerLoaded && !musicTransport.active {
                    musicTransport.setGain(min(GainPolicy.initial, settings.gainDB, musicTransport.gain))
                }
            }
        }
    }
    @Published private(set) var temporaryRate: PlaybackRate.Temporary?
    var temporaryChoices: [Double] {
        guard let plan = playbackRate(automatic: true) else { return [] }
        return PlaybackRate.temporaryRates(for: plan.device).filter { $0 <= plan.render }
    }
    func chooseTemporaryRate(_ rate: Double?) {
        guard !isLocked else { return }
        guard let rate else { restoreRate(); return }
        guard let deviceRate, temporaryChoices.contains(rate) else { return }
        temporaryRate = PlaybackRate.Temporary(device: deviceRate, render: rate)
    }
    func restoreRate() {
        if temporaryRate != nil { temporaryRate = nil }
    }
    @Published private(set) var compatibility = false
    func setCompatibility(_ enabled: Bool) {
        guard !isLocked, let deviceRate, PlaybackRate.offersChoice(deviceRate) else { return }
        restoreRate()
        compatibility = enabled
    }
    @Published var tab = 0 {
        didSet {
            if tab == 1 { musicAdvanced = false }
            armTimer()
            if !spectrumVisible { resetSpectrum() }
        }
    }
    @Published var needle = false
    @Published var menuBarDisplay: MenuBarDisplay = .remaining
    private var needsOutputConfirmation = false
    @Published var error: String? {
        didSet {
            // Dismissing the warning doesn't confirm an output. A new error supersedes it.
            if error != nil { needsOutputConfirmation = false }
        }
    }
    @Published var message = ""
    static var preferredLanguage: String {
        let language = Locale.preferredLanguages.first ?? "en"
        return language.hasPrefix("ko") ? "ko" : (language.hasPrefix("ja") ? "ja" : "en")
    }
    @Published var language = AppModel.preferredLanguage {
        didSet { widgetPublisher?.changed(self) }
    }
    @Published private(set) var updateChannel: UpdateChannel = .installedDefault
    @Published var openUpdateSettings = false
    let updates: UpdateCheck
    @Published private(set) var installingUpdate = false
    lazy var updateInstaller: any UpdateInstalling = UpdateInstaller()
    @Published var sessionHistory = SessionHistory()
    @Published var finishedSession: SessionRecord?
    @Published var historyError: String?
    var sessionRecorder: SessionRecorder?
    var historyWritable = true
    var lastHistorySave: Double = -.infinity
    let historyWriter: SessionHistoryWriter
    @Published var notificationsEnabled = false
    @Published var notificationPermission: NotificationPermission = .notRequested
    @Published var notificationBusy = false
    @Published var notificationMessage = ""
    let notifications: any SessionNotifying
    var notificationTask: Task<Void, Never>?
    let musicTransport: MusicTransport
    @Published var musicAdvanced = false
    var playerHome: Bool { tab == 1 && !musicAdvanced }
    @Published private var prefersMusicControls = false
    var showsMusicControls: Bool { musicTransport.active || (prefersMusicControls && !burnInBusy) }
    var playerCommands: Bool { mainWindowIsVisible ? playerHome && !burnInBusy : showsMusicControls }

    func chooseMusicControls(_ music: Bool) {
        guard !isLocked else { return }
        prefersMusicControls = music
        if music { preparePlayer() }
    }

    func selectMusicTabIfNeeded() {
        if showsMusicControls { tab = 1 }
    }

    private enum QueueOrigin: Equatable {
        case presets(PresetMusic)
        case library([String])
    }
    private var queueOrigin: QueueOrigin?
    var playerLoaded: Bool { queueOrigin != nil }

    func musicDidStart() {
        if !prefersMusicControls { prefersMusicControls = true }
    }

    func openPlayer(path: String? = nil) {
        musicAdvanced = false
        guard !isLocked else { return }
        prefersMusicControls = true
        preparePlayer(path: path)
    }
    private func preparePlayer(path: String? = nil) {
        let origin: QueueOrigin = settings.selectedMusicSource == .preset || music.isEmpty
            ? .presets(settings.selectedMusicPreset) : .library(music)
        // Keep the listening queue and position across tabs until the music source changes.
        if path == nil && queueOrigin == origin { return }
        let tracks: [MusicTransport.Track]
        let selected: Int
        switch origin {
        case .presets(let preset):
            tracks = PresetMusic.allCases.compactMap { item in
                guard let file = try? resourceFiles.url(filename: item.filename) else { return nil }
                return MusicTransport.Track(title: item.label, path: file.path)
            }
            selected = tracks.firstIndex { $0.title == preset.label } ?? 0
        case .library(let files):
            tracks = files.map { MusicTransport.Track(title: URL(fileURLWithPath: $0).lastPathComponent, path: $0) }
            selected = tracks.firstIndex { $0.path == path } ?? 0
        }
        refreshOutputInfo()
        queueOrigin = origin
        musicTransport.open(self, tracks: tracks, selected: selected)
    }
    func closePlayer() {
        musicTransport.close()
        queueOrigin = nil
        prefersMusicControls = false
    }
    @Published var music: [String] = []
    @Published var musicInspection: [MusicInspection] = []
    var verifiedOutputs: [VerifiedOutput] = []
    @Published var routeEvents: [OutputRouteEvent] = []
    @Published var routeHistoryUnavailable = false
    @Published var outputLog = OutputPlaybackLog()
    @Published var outputLogUnavailable = false
    private var runObservation: OutputObservation?
    @Published var outputRate = 0.0
    @Published var outputDetails: OutputDeviceDetails?
    @Published var physicalOutput: PhysicalOutput?
    @Published var selectedMusic = Set<String>()
    var playbackMusic: [String] { music.filter { selectedMusic.contains($0) } }
    var musicSeconds: Double { musicInspection.reduce(0) { selectedMusic.contains($1.path) ? $0 + $1.seconds : $0 } }
    @Published var libraryBusy = false
    @Published var presets: [PresetDocument] = []
    @Published var presetSelection = ""
    @Published var presetName = ""
    @Published var gainPresetLibrary = GainPresetLibrary()
    @Published var gainPresetSelection = ""
    @Published var scheduleDate = ScheduleRules.tomorrow(at: Date())
    @Published var repeatDays = 0
    @Published var sessionCount = 1
    @Published var armed: Date? { didSet { widgetPublisher?.changed(self) } }
    @Published var scheduleMessage = ""
    @Published var schedulingPresets: [SchedulingPreset] = [
        SchedulingPreset(name: "02:00 once", time: "02:00", repeatDays: 0, sessions: 1),
        SchedulingPreset(name: "02:00 daily for 3 days", time: "02:00", repeatDays: 1, sessions: 3)
    ]
    @Published var schedulingPresetSelection = ""
    @Published var schedulingPresetName = ""
    @Published var dacSelection = ""
    @Published var dacProfiles: [DACProfile] = []
    @Published var macProfiles: [MacProfile] = []
    @Published var themeState = ThemeState(choice: "system", theme: nil, audiophile: false)
    var customTheme: ThemeDocument? { themeState.theme }
    var appearance: String { customTheme.map { $0.prefersDark ? "dark" : "light" } ?? themeState.choice }
    var audiophile: Bool {
        get { themeState.audiophile }
        set { themeState.audiophile = newValue }
    }
    @Published var themes: [ThemeDocument] = []
    @Published var colorToken = "accent"
    let scheduleTicker = MainRunLoopTicker()
    let scheduleDisplay = ScheduleDisplay()
    var repeatAnchor: Date?
    @Published var repeatRemaining = 0
    var themeSaveTask: Task<Void, Never>?
    var uiSaveTask: Task<Void, Never>?
    var libraryTask: Task<Void, Never>?
    var libraryRevision = 0
    private var sessionGeneration = 0
    @Published var showingEarphoneCheck = false
    @Published private(set) var outputCheckSeconds: Int?
    @Published private(set) var checkIndex = 0
    private(set) var outputChecks: [OutputCheck] = []
    var checkDuration: Int { outputChecks.count * 5 }
    @Published private(set) var outputCheck: OutputCheck = .mono
    @Published private(set) var checkingRight = false
    let checkDisplay = PlaybackDisplay()
    var outputCheckLabel: String {
        if outputCheck == .alternate { return t(checkingRight ? "Right only" : "Left only") }
        return t(outputCheck.label)
    }
    var stereoAvailable: Bool { (outputDetails?.outputChannels ?? 2) >= 2 }
    private var outputCheckTask: Task<Void, Never>?
    var checkingOutput: Bool { outputCheckSeconds != nil }
    let modelIdentifier = AudioDevices.modelIdentifier
    var isLocked: Bool { musicTransport.active || burnInBusy }
    var burnInBusy: Bool { installingUpdate || checkingOutput || state.locksSettings || armed != nil || libraryBusy || planRun?.isActive == true }
    var selectedDAC: DACProfile? { dacProfiles.first { $0.name == dacSelection } }
    var macProfile: MacProfile? { macProfiles.first { $0.identifiers.contains(modelIdentifier) } }
    @Published var editingTheme = false
    var presentWindow: ((TerminalWindow) -> Void)?
    var terminalPort: TerminalPort?
    var quickSessionDefaults: QuickSessionDefaults?
    let terminal: Bool
    private let audio = PlaybackEngine()
    private let monitor = DeviceMonitor()
    let awake = SleepPrevention()
    let storage: SettingsStore
    private let ticker = MainRunLoopTicker()
    private var foreground = true
    @Published private var mainWindowIsVisible = false
    private let catalog: [String: [String: String]]
    private let resourceFiles: ResourceFiles
    let releases: [Release]
    private var sessionSettingsUnavailable = false
    var device: OutputDevice? { devices.first { $0.uid == selectedUID } }
    var renderSampleRate: Double? { audio.renderSampleRate }
    var sessionDurationSeconds: Double {
        if goalSelected { return goalTiming?.sessionSeconds ?? 0 }
        return Double(planRun?.currentMinutes ?? settings.durationMinutes) * 60
    }
    var remaining: Double { max(0, sessionDurationSeconds - snapshot.elapsed) }

    init(storage: SettingsStore = SettingsStore(), notifications: (any SessionNotifying)? = nil,
         musicTransport: MusicTransport? = nil, updates: UpdateCheck? = nil, terminal: Bool = false) {
        self.terminal = terminal
        self.updates = updates ?? UpdateCheck()
        self.musicTransport = musicTransport ?? MusicTransport()
        self.storage = storage
        self.notifications = notifications ?? SessionNotifications()
        historyWriter = SessionHistoryWriter(directory: storage.directory)
        let installedBundle = Bundle.main.resourceURL?.appendingPathComponent("Cinder_CinderApp.bundle")
        let installed = installedBundle.flatMap { Bundle(url: $0)?.resourceURL }
        let directory: URL
        if let installed, FileManager.default.fileExists(atPath: installed.path) { directory = installed }
        else { directory = Bundle.module.resourceURL! }
        let resources = ResourceFiles(root: directory)
        resourceFiles = resources
        var loadingErrors: [String] = []
        var translations: [String: [String: String]] = [:]
        for (language, filename) in [("en", "lang_en"), ("ko", "lang_ko"), ("ja", "lang_jp")] {
            do { translations[language] = try resources.decode([String: String].self, filename: filename + ".json") }
            catch { loadingErrors.append(error.localizedDescription) }
        }
        catalog = translations
        do { releases = try resources.decode(Changelog.self, filename: "changelog.json").releases }
        catch { releases = []; loadingErrors.append(error.localizedDescription) }
        if !loadingErrors.isEmpty { self.error = loadingErrors.joined(separator: "\n") }
        do {
            dacProfiles = try resources.decode([DACProfile].self, filename: "dac-profiles.json")
            macProfiles = try resources.decode([MacProfile].self, filename: "mac-profiles.json")
            for file in ["cinder-dark.json", "cinder-light.json", "cinder-high-contrast.json"] {
                let theme = try resources.decode(ThemeDocument.self, filename: file); try theme.validate(); themes.append(theme)
            }
            for file in ["30-min.json", "20-hours.json", "30-hours.json", "50-hours.json"] {
                let preset = try resources.decode(PresetDocument.self, filename: file); try preset.validate(); presets.append(preset)
            }
        } catch { self.error = error.localizedDescription }
        do { verifiedOutputs = try resources.decode([VerifiedOutput].self, filename: "verified-outputs.json") }
        catch { self.error = error.localizedDescription }
        loadRouteHistory()
        do { outputLog = try OutputPlaybackLog.load(from: storage.directory) }
        catch { outputLogUnavailable = true }
        do { settings = try storage.load() }
        catch { sessionSettingsUnavailable = true }
        refreshDevices()
        do {
            if let ui = try storage.loadUI() {
                language = ui.language; themeState.choice = ui.appearance; needle = ui.needle
                menuBarDisplay = ui.menuBarDisplay ?? .remaining
                if devices.contains(where: { $0.uid == ui.outputUID }) {
                    selectedUID = ui.outputUID
                }
            }
        } catch { self.error = error.localizedDescription }
        do { updateChannel = ReleaseLookup().effectiveChannel(try storage.loadUpdatePreferences().channel) }
        catch { self.error = t("Update channel could not be loaded. Choose a channel to save it again.") }
        monitor.start(devicesChanged: { [weak self] in self?.refreshDevices() },
                      defaultChanged: { [weak self] in self?.updateSystemOutput(AudioDevices.defaultOutput) })
        updateSystemOutput(AudioDevices.defaultOutput)
        audio.configurationChanged = { [weak self] in self?.fail(CinderError.deviceChanged) }
        loadCustomizations()
        loadSchedulingPresets()
        loadGainPresets()
        if !terminal { restoreMusicLibrary() }
        refreshOutputInfo()
        loadSessionHistory()
        enforceEarphoneGain()
        if let sessionSettingsIssue { self.error = sessionSettingsIssue }
        guard !terminal else { return }
        widgetPublisher = WidgetPublisher()
        widgetPublisher?.changed(self)
        do { notificationsEnabled = try storage.loadNotificationPreferences().enabled }
        catch { notificationMessage = t("Notification settings could not be loaded.") }
    }
    func t(_ text: String) -> String { catalog[language]?[text] ?? text }

    var appDisplayName: String { localizedAppName(Identity.name) }

    func localizedAppName(_ name: String) -> String {
        guard language == "ko", name == "Cinder (Beta)" else { return name }
        return "Cinder (\(t("Beta")))"
    }
    var updateBusy: Bool { isLocked || musicTransport.busy }

    func installUpdate(_ release: ReleaseUpdate) {
        guard !updateBusy, updates.state == .result(.available(release)),
              updates.transfer != .downloading, release.archiveSize != nil,
              updateInstaller.supported else { return }
        updates.terminalSelection = nil
        installingUpdate = true
        do {
            try updateInstaller.install(release) { [weak self] in self?.installingUpdate = false }
        } catch {
            installingUpdate = false
            self.error = t("Could not start the update. Try again or download the DMG.")
        }
    }

    func selectUpdateChannel(_ channel: UpdateChannel) {
        guard !installingUpdate, ReleaseLookup().effectiveChannel(channel) == channel else { return }
        do {
            try storage.saveUpdatePreferences(UpdatePreferences(channel: channel))
            if updateChannel != channel { updates.reset() }
            updateChannel = channel
        } catch { self.error = t("Update channel could not be saved. Your previous choice is unchanged.") }
    }

    func switchToStable(_ version: String) {
        guard updateChannel == .beta, updates.stableVersion == version,
              updates.terminalSelection == nil, updates.transfer != .downloading, !installingUpdate else { return }
        selectUpdateChannel(.stable)
        guard updateChannel == .stable else { return }
        openUpdateSettings = true
        selectWindow(.settings)
    }

    /// Selection must refresh validation and persist even when the main window is closed.
    func selectOutput(_ uid: String) {
        guard !isLocked, uid.isEmpty || devices.filter({ $0.uid == uid }).count == 1 else { return }
        applyOutputSelection(uid)
        saveUI()
    }
    func applyOutputSelection(_ uid: String) {
        selectedUID = uid
        refreshOutputInfo()
        guard needsOutputConfirmation, device != nil, outputProblem == nil else { return }
        needsOutputConfirmation = false
        error = nil
        if state == .failed { state = .idle }
    }
    var systemOutputName: String {
        guard let name = systemOutput?.name, !name.isEmpty else { return t("Not reported") }
        return name
    }
    var outputRouteDescription: String {
        "Cinder  " + (device?.name ?? t("Select output")) + "\nmacOS  " + systemOutputName
    }
    func updateSystemOutput(_ output: SystemOutput?) {
        guard systemOutput != output else { return }
        let previous = systemOutput
        let selected = device
        let monitoring = state.locksSettings || checkingOutput || armed != nil || musicTransport.active
        audio.verifyOutput()
        musicTransport.verifyOutput()
        systemOutput = output
        if monitoring, let selected, previous?.id != output?.id {
            saveRouteChange(OutputRouteEvent(.systemChanged, selected: selected.name,
                                             from: previous?.name, to: output?.name))
        }
    }
    func refreshDevices() {
        updateSystemOutput(AudioDevices.defaultOutput)
        do { updateDevices(try AudioDevices.outputs()) }
        catch { updateDevices([], readFailed: true); self.error = error.localizedDescription }
    }
    func updateDevices(_ available: [OutputDevice], readFailed: Bool = false) {
        let previous = device
        checkPreviousQuickOutput(in: available)
        devices = available
        if let previous, !previous.matches(device) {
            if state.locksSettings || armed != nil || checkingOutput { fail(CinderError.deviceChanged) }
            if musicTransport.active { musicTransport.validate(nil, rate: nil) }
            if selectedUID == previous.uid { selectedUID = "" }
            saveUI()
            saveRouteChange(OutputRouteEvent(readFailed ? .unavailable : .disconnected, selected: previous.name))
        }
        refreshOutputInfo()
    }
    func refreshOutputInfo() {
        monitor.watchOutput(of: device) { [weak self] in self?.refreshDevices() }
        audio.verifyOutput()
        physicalOutput = device.flatMap(AudioDevices.physicalOutput)
        outputDetails = device.map { AudioDevices.details($0) }
        outputRate = outputDetails?.sampleRate ?? 0
        if musicTransport.active { musicTransport.validate(device, rate: deviceRate) }
        if let plan = audio.activePlan, let deviceRate, plan.device != deviceRate {
            fail(CinderError.deviceChanged)
        }
        if let temporaryRate, temporaryRate.device != deviceRate {
            if state.locksSettings || armed != nil || checkingOutput { fail(CinderError.deviceChanged) }
            restoreRate()
        }
    }
    var deviceRate: Double? {
        guard device != nil else { return nil }
        return outputDetails?.sampleRate ?? (outputRate > 0 ? outputRate : nil)
    }
    func playbackRate(automatic: Bool = false) -> PlaybackRate? {
        guard let deviceRate else { return nil }
        return PlaybackRate(device: deviceRate, compatibility: !automatic && compatibility,
                            temporary: automatic ? nil : temporaryRate)
    }
    var outputPlan: PlaybackRate? { playbackRate() }
    var sessionSettingsIssue: String? {
        guard sessionSettingsUnavailable else { return nil }
        return t("Cannot read the saved gain. Restore swift-session-v1.json and reopen Cinder.")
    }
    var outputProblem: String? {
        if let sessionSettingsIssue { return sessionSettingsIssue }
        // The active earphone and its gain limit live in the session history file.
        guard historyWritable else { return t("Cannot verify earphone gain limits. Restore session history and reopen Cinder.") }
        // Some drivers omit their nominal rate. The selected output node is authoritative at start.
        guard let deviceRate, PlaybackRate(device: deviceRate) == nil else { return nil }
        return t("Unsupported device rate")
    }
    var canCheckOutput: Bool { !isLocked && device != nil && outputProblem == nil }
    var musicProblem: String? {
        if goalSelected && goalTiming == nil { return t("Choose a new goal or another session plan.") }
        return musicProblem(for: runSettings)
    }
    func musicProblem(for settings: SessionSettings) -> String? {
        if let outputProblem { return outputProblem }
        do { try settings.validatePlayback() } catch { return t(error.localizedDescription) }
        guard settings.selectedProgram.usesMusic else { return nil }
        if settings.selectedMusicSource == .preset { return nil }
        if settings.selectedProgram == .music && selectedMusic.isEmpty { return t("Choose tracks or Preset Music in Music.") }
        if musicInspection.contains(where: { selectedMusic.contains($0.path) && $0.issue != nil }) { return t("Remove unsupported files before starting.") }
        return nil
    }
    func applyHours(_ hours: Double) {
        guard !isLocked else { return }
        var proposed = settings; proposed.hours = hours
        var plan = proposed.selectedPlan; plan.mode = .custom; proposed.playbackPlan = plan
        do { try proposed.validate() } catch { self.error = error.localizedDescription; return }
        goalSelected = false
        settings = proposed; resetProgressForConfiguration(); savePlanPreference()
    }
    func applyMinutes(_ minutes: Int) {
        guard !isLocked else { return }
        do { applyHours(try PlaybackDuration.hours(fromMinutes: minutes)) }
        catch { self.error = t(error.localizedDescription) }
    }
    func resetProgressForConfiguration() {
        finishedSession = nil
        planRun = nil
        snapshot = AudioSnapshot()
        if state == .completed { state = .idle }
    }
    func checkOutput(_ check: OutputCheck = .mono) {
        runOutputChecks([check])
    }
    func runOutputChecks(_ checks: [OutputCheck], completed: (@MainActor () -> Void)? = nil) {
        guard !isLocked, let device, let first = checks.first, checks.count <= 6 else { return }
        if let outputProblem { error = outputProblem; return }
        guard !checks.contains(where: \.requiresStereo) || stereoAvailable else {
            error = t("This check requires stereo output.")
            return
        }
        enforceEarphoneGain()
        let gain = settings.gainDB
        error = nil
        outputChecks = checks
        checkIndex = 0
        outputCheck = first
        checkingRight = false
        outputCheckSeconds = checkDuration
        outputCheckTask = Task { [weak self] in
            guard !Task.isCancelled, let self else { return }
            do {
                try await audio.startOutputChecks(device: device, gain: gain, checks: checks,
                                                  compatibility: compatibility, temporary: temporaryRate)
                try Task.checkCancellation()
                refreshOutputInfo()
                try Task.checkCancellation()
                var observation = audio.activePlan.map { OutputObservation(output: device, plan: $0, check: true) }
                // Use a separate diagnostic collector, never a burn-in history entry.
                var diagnostics = SessionRecorder(settings: SessionSettings(), outputName: device.name,
                                                  now: Date(), uptime: ProcessInfo.processInfo.systemUptime)
                let deadline = ContinuousClock.now + .seconds(checkDuration + 3)
                while !Task.isCancelled {
                    if audio.outputBufferInvalid { throw CinderError.deviceChanged }
                    let sample = audio.snapshot()
                    audio.collectDiagnostics(into: &diagnostics)
                    observation?.observe(sample, diagnostics: diagnostics.record.diagnostics)
                    if sample.finished {
                        endOutputCheck()
                        if let observation, checks.contains(where: { $0 != .silence }) {
                            saveObservation(observation, sample: sample)
                        }
                        completed?()
                        return
                    }
                    checkDisplay.update(sample)
                    let index = min(checks.count - 1, Int(sample.elapsed / 5))
                    if checkIndex != index {
                        checkIndex = index
                        outputCheck = checks[index]
                    }
                    let right = outputCheck == .alternate && sample.elapsed - Double(index * 5) >= 2.5
                    if checkingRight != right { checkingRight = right }
                    updateSpectrum()
                    guard ContinuousClock.now < deadline else { throw CinderError.audio("Output check timed out.") }
                    let seconds = max(1, Int(ceil(Double(checkDuration) - sample.elapsed)))
                    if outputCheckSeconds != seconds { outputCheckSeconds = seconds }
                    try await Task.sleep(for: .milliseconds(100))
                }
            } catch {
                if !Task.isCancelled { fail(error) }
            }
        }
    }
    private func endOutputCheck() {
        outputCheckTask?.cancel()
        outputCheckTask = nil
        audio.shutdown()
        outputCheckSeconds = nil
        outputChecks = []
        restoreRate()
        checkDisplay.update(AudioSnapshot())
        resetSpectrum()
    }
    func start() {
        guard !isLocked else { return }
        if let startIssue { error = startIssue; return }
        do {
            planRun = !goalSelected && settings.selectedPlan.mode == .split40
                ? try PlaybackPlanRun(plan: settings.selectedPlan, customMinutes: settings.customDurationMinutes, program: settings.selectedProgram)
                : nil
        } catch { self.error = t(error.localizedDescription); return }
        startCurrentSession()
    }
    func startCurrentSession(from position: AudioSnapshot = AudioSnapshot()) {
        guard !checkingOutput, !state.locksSettings, armed == nil, !libraryBusy else { return }
        guard let device else { fail(CinderError.noDevice); return }
        if let outputProblem { fail(CinderError.audio(outputProblem)); return }
        enforceEarphoneGain()
        let gainLimit = activeEarphone?.maximumGainDB
        let goalDuration = goalTiming?.sessionSeconds
        guard !goalSelected || goalDuration != nil else { fail(CinderError.invalidDuration); return }
        var selectedSettings = runSettings
        if !goalSelected { selectedSettings.hours = sessionDurationSeconds / 3600 }
        selectedSettings.playbackPlan = nil
        do { try selectedSettings.validatePlayback() } catch { fail(error); return }
        state = .preparing; snapshot = position; error = nil
        if sessionRecorder == nil { beginSessionRecord() }
        let selectedMusic = settings.selectedMusicSource == .preset ? [] : playbackMusic
        sessionGeneration += 1
        let ticket = sessionGeneration
        Task {
            guard ticket == sessionGeneration, state == .preparing else { return }
            do {
                let presetURL: URL?
                if selectedSettings.selectedProgram.usesMusic && selectedSettings.selectedMusicSource == .preset {
                    presetURL = try resourceFiles.url(filename: selectedSettings.selectedMusicPreset.filename)
                } else { presetURL = nil }
                try await audio.start(device: device, settings: selectedSettings, music: selectedMusic, presetURL: presetURL,
                                      offset: position.elapsed, gainLimit: gainLimit, goalDuration: goalDuration,
                                      compatibility: compatibility, temporary: temporaryRate)
                guard ticket == sessionGeneration, state == .preparing else { return }
                refreshOutputInfo()
                guard ticket == sessionGeneration else { return }
                runObservation = audio.activePlan.map {
                    OutputObservation(output: device, plan: $0, startSignal: position.sound,
                                      check: false, diagnostics: sessionRecorder?.record.diagnostics)
                }
                state = .playing
                updateSessionRecord(snapshot: audio.snapshot(), force: true)
                if repeatAnchor != nil { scheduleMessage = t("Scheduled session started.") }
                if settings.keepAwake { awake.begin() }
                armTimer()
            } catch is CancellationError { }
            catch { if ticket == sessionGeneration { fail(error) } }
        }
    }
    func togglePause() {
        if state == .playing { audio.pause(); state = .pausing }
        else if state == .paused {
            do { try audio.resume() } catch { fail(error); return }; state = .playing
            updateSessionRecord(snapshot: audio.snapshot(), force: true)
            if settings.keepAwake { awake.begin() }
        }
        armTimer()
    }
    func stop() {
        if musicTransport.active { musicTransport.stopPlayback(); return }
        runObservation = nil
        if checkingOutput { endOutputCheck(); return }
        sessionGeneration += 1
        cancelSchedule()
        if state == .preparing { finishSessionRecord(.stopped); audio.shutdown(); awake.end(); state = .idle; return }
        if state == .paused { finishSessionRecord(.stopped, snapshot: audio.snapshot()); audio.shutdown(); awake.end(); state = .idle; armTimer(); return }
        guard state.locksSettings else { return }
        audio.stop(); state = .stopping; armTimer()
    }
    var gainControlsDisabled: Bool { musicTransport.active || checkingOutput || device == nil || libraryBusy || armed != nil || [.preparing, .pausing, .stopping].contains(state) }
    var maximumAppGain: Double {
        guard let limit = activeEarphone?.maximumGainDB else { return GainPolicy.maximum }
        return max(GainPolicy.minimum, limit - Double(boost.db))
    }
    var maximumBoost: Int {
        guard let limit = activeEarphone?.maximumGainDB else { return BandBoost.levels.upperBound }
        return min(BandBoost.levels.upperBound, Int(limit - GainPolicy.minimum))
    }
    func enforceEarphoneGain() {
        if playerLoaded && musicTransport.gain > maximumAppGain { musicTransport.setGain(maximumAppGain) }
        if settings.gainDB > maximumAppGain { setGain(maximumAppGain) }
    }
    var canAdjustBoost: Bool { (state == .playing || state == .paused) && maximumBoost > 0 }
    func setBoost(_ value: BandBoost) {
        guard canAdjustBoost else { return }
        let next = BandBoost(value.band, db: min(maximumBoost, value.db))
        guard next != boost else { return }
        boost = next
        enforceEarphoneGain()
        audio.setBoost(next)
    }
    var resetGain: Double { min(maximumAppGain, settings.resetGainDB ?? GainPolicy.initial) }
    var resetGainDescription: String {
        t(settings.resetGainDB == nil ? "Reset to initial gain" : "Reset to default gain") + " " + GainPolicy.display(resetGain)
    }
    func saveGainDefault() {
        guard !gainControlsDisabled else { return }
        if let sessionSettingsIssue { error = sessionSettingsIssue; return }
        do {
            let gain = settings.gainDB
            try storage.saveGainDefault(gain)
            settings.resetGainDB = gain
        } catch { self.error = error.localizedDescription }
    }
    func adjustGain(_ delta: Double) {
        guard !gainControlsDisabled else { return }
        setGain(min(GainPolicy.maximum, max(GainPolicy.minimum, settings.gainDB + delta)))
    }
    func resetAppGain() {
        guard !gainControlsDisabled else { return }
        setGain(resetGain)
    }
    func setGain(_ gain: Double) {
        guard !checkingOutput else { return }
        do {
            try GainPolicy.validate(gain)
            settings.gainDB = min(gain, maximumAppGain)
            audio.setGain(settings.gainDB)
            updateSessionRecord(snapshot: snapshot, force: true)
        } catch { self.error = error.localizedDescription }
    }
    func save() {
        if let sessionSettingsIssue { error = sessionSettingsIssue; return }
        do { _ = try storage.load() }
        catch {
            sessionSettingsUnavailable = true
            self.error = sessionSettingsIssue
            return
        }
        do { try storage.save(settings); message = t("Settings saved.") }
        catch { self.error = error.localizedDescription }
    }
    func saveUI() {
        guard !terminal else { return }
        uiSaveTask?.cancel()
        uiSaveTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 300_000_000) } catch { return }
            guard !Task.isCancelled else { return }
            self?.persistUI()
        }
    }
    func persistUI(outputUID: String) throws {
        // A failed load leaves the app with defaults. Never write those over unreadable preferences.
        do { _ = try storage.loadUI() }
        catch {
            throw CinderError.audio(t("Cinder could not read swift-ui-v1.json. The file was left unchanged."))
        }
        try storage.saveUI(UIPreferences(language: language, appearance: appearance, needle: needle,
                                         outputUID: outputUID, menuBarDisplay: menuBarDisplay))
    }
    func persistUI() {
        do { try persistUI(outputUID: quickSessionDefaults?.outputUID ?? selectedUID) }
        catch { self.error = error.localizedDescription }
    }
    func active(_ value: Bool) {
        foreground = value
        if value { refreshOutputInfo() }
        armTimer()
    }
    func mainWindowVisible(_ value: Bool) {
        mainWindowIsVisible = value
        if !value { resetSpectrum() }
        armTimer()
    }
    var spectrumVisible: Bool {
        showsSpectrum && mainWindowIsVisible && (tab == 0 || tab == 2) && (state == .playing || checkingOutput)
    }
    private func updateSpectrum() {
        if spectrumVisible, let levels = audio.spectrum() { spectrumDisplay.levels = levels }
    }
    private func resetSpectrum() {
        audio.clearSpectrum()
        if !spectrumDisplay.levels.isEmpty { spectrumDisplay.levels = [] }
    }
    private func armTimer() {
        guard state.locksSettings, state != .preparing, state != .paused else { ticker.stop(); return }
        let interval = state == .stopping || state == .pausing || (foreground && mainWindowIsVisible && [0, 2].contains(tab) && state == .playing) ? 0.1 : 1.0
        ticker.start(interval: interval) { [weak self] in self?.tick() }
    }
    func collectDiagnostics() {
        guard var recorder = sessionRecorder else { return }
        let count = recorder.record.diagnostics?.detected
        let overflow = recorder.record.diagnostics?.overflow
        audio.collectDiagnostics(into: &recorder)
        if count != recorder.record.diagnostics?.detected || overflow != recorder.record.diagnostics?.overflow {
            // Refresh open diagnostics now, keeping the normal checkpoint write cadence.
            objectWillChange.send()
            sessionRecorder = recorder
        }
    }
    func markPlaybackGap(for id: UUID) {
        guard state == .playing, sessionRecorder?.record.id == id else { return }
        updateSessionRecord(snapshot: audio.snapshot(), force: true, markGap: true)
    }
    private func tick() {
        if audio.outputBufferInvalid { fail(CinderError.deviceChanged); return }
        var value = audio.snapshot()
        if value.paused { value.peakDB = -.infinity; value.rmsDB = -.infinity }
        snapshot = value
        updateSpectrum()
        updateSessionRecord(snapshot: value)
        runObservation?.observe(value, diagnostics: sessionRecorder?.record.diagnostics)
        if audio.musicInterrupted && state != .stopping {
            fail(CinderError.audio("Music stream interrupted"))
            return
        }
        if snapshot.finished {
            let stopped = state == .stopping
            audio.shutdown(); awake.end(); state = stopped ? .idle : .completed; armTimer()
            if !stopped, let observation = runObservation { saveObservation(observation, sample: value) }
            runObservation = nil
            if stopped { finishSessionRecord(.stopped) }
            else {
                sessionRecorder?.completeSession()
                planRun?.finishSession(at: Date())
                if let next = planRun?.nextStart {
                    snapshot = AudioSnapshot()
                    armed = next; scheduleMessage = t("Resting between sessions")
                    updateSessionRecord(snapshot: AudioSnapshot(), force: true)
                    armScheduleTimer()
                } else { finishSessionRecord(.completed); rearmRepeat() }
            }
        } else if snapshot.paused && state == .pausing {
            audio.suspendAfterPause(); state = .paused; awake.end(); armTimer()
            updateSessionRecord(snapshot: value, force: true)
        }
    }
    func fail(_ failure: Error) {
        runObservation = nil
        restoreRate()
        let outcome: SessionOutcome
        if let error = failure as? CinderError, case .deviceChanged = error { outcome = .deviceChanged }
        else { outcome = .failed }
        defer {
            error = t(failure.localizedDescription)
            needsOutputConfirmation = outcome == .deviceChanged
        }
        if checkingOutput {
            endOutputCheck()
            return
        }
        sessionGeneration += 1
        finishSessionRecord(outcome, snapshot: state == .preparing ? nil : audio.snapshot())
        cancelSchedule()
        audio.shutdown(); awake.end(); state = .failed; armTimer()
    }
    func shutdown() {
        presentWindow = nil
        terminalPort = nil
        if playerLoaded { closePlayer() }
        updates.reset()
        if checkingOutput { endOutputCheck() }
        finishSessionRecord(.appQuit, snapshot: state == .preparing ? nil : audio.snapshot())
        widgetPublisher?.shutdown(self)
        historyWriter.flush()
        libraryRevision += 1; libraryTask?.cancel(); libraryTask = nil
        uiSaveTask?.cancel()
        themeSaveTask?.cancel()
        if !terminal { persistUI(); persistTheme() }
        sessionGeneration += 1; cancelSchedule(); ticker.stop(); monitor.stop(); audio.shutdown(); awake.end()
    }
}
