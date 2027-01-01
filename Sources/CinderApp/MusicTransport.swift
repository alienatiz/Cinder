import AppKit
import CinderAudio
import CinderCore
import CinderPlatform
import UniformTypeIdentifiers

/// Shared across tabs. No playback plan, repeat timer or history writer.
@MainActor final class MusicTransport: ObservableObject {
    struct Track {
        let title: String
        let path: String
    }
    @Published private(set) var queue: [Track] = []
    @Published private(set) var index = 0
    @Published private(set) var source: MusicInspection?
    @Published private(set) var position = 0.0
    enum Phase { case idle, loading, ready, advancing, playing, paused }
    // Update shared commands on transport changes, never on the position ticker.
    @Published private(set) var phase = Phase.idle {
        didSet { if oldValue != phase { owner?.objectWillChange.send() } }
    }
    var playing: Bool { phase == .playing }
    var busy: Bool { phase == .loading || phase == .advancing }
    @Published private(set) var issue: String?
    @Published private(set) var gain = GainPolicy.initial
    @Published private(set) var outputRate: Double?
    private let makePlayer: @MainActor (MusicInspection, OutputDevice, Double) throws -> MusicPlayer
    private var session: MusicPlayer?
    private var inspection: Task<Void, Never>?
    private let ticker = MainRunLoopTicker()
    private var route: OutputDevice?
    private var lastRefresh = ContinuousClock.now
    private var generation = 0
    private weak var owner: AppModel?
    var active: Bool { phase == .playing || phase == .paused || phase == .advancing }
    var title: String { queue.indices.contains(index) ? queue[index].title : "" }
    var canPlay: Bool {
        guard let owner, !owner.burnInBusy, owner.device != nil, owner.outputProblem == nil else { return false }
        return source != nil && !busy
    }
    var canStop: Bool { active || position > 0 }
    var duration: Double { session?.duration ?? source?.seconds ?? 0 }

    init(makePlayer: @escaping @MainActor (MusicInspection, OutputDevice, Double) throws -> MusicPlayer = {
        try MusicPlayer(track: $0, output: $1, gain: $2)
    }) {
        self.makePlayer = makePlayer
    }

    func open(_ model: AppModel, tracks: [Track], selected: Int) {
        close()
        owner = model
        gain = min(model.settings.gainDB, GainPolicy.initial, model.maximumAppGain)
        setQueue(tracks, selected: selected)
    }

    func chooseTracks() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK, owner != nil else { return }
        guard panel.urls.count <= 100 else { issue = "Select at most 100 files."; return }
        setQueue(panel.urls.map { Track(title: $0.lastPathComponent, path: $0.path) }, selected: 0)
    }

    func setQueue(_ tracks: [Track], selected: Int) {
        stop()
        queue = tracks
        index = tracks.indices.contains(selected) ? selected : 0
        source = nil
        issue = nil
        if !tracks.isEmpty { select(index, autoplay: false) }
    }

    func select(_ next: Int, autoplay: Bool) {
        guard queue.indices.contains(next) else { return }
        stop()
        index = next
        source = nil
        issue = nil
        phase = autoplay ? .advancing : .loading
        let path = queue[next].path
        let original = owner?.device
        let ticket = generation
        inspection = Task { [weak self] in
            let work = Task.detached(priority: .userInitiated) { MusicInspection.inspect([path], forPlayer: true).first }
            let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard let self, !Task.isCancelled, ticket == self.generation else { return }
            self.inspection = nil
            guard let result, result.issue == nil else {
                self.phase = .idle
                self.issue = result?.issue ?? "Cannot decode this file."
                return
            }
            self.source = result
            self.phase = .ready
            if autoplay {
                guard original?.matches(self.owner?.device) == true else { self.deviceChanged(); return }
                self.toggle()
            }
        }
    }

    func skip(_ offset: Int) {
        guard !busy, owner?.burnInBusy == false else { return }
        select(index + offset, autoplay: playing)
    }

    func setGain(_ value: Double) {
        guard value.isFinite, let owner else { return }
        gain = max(GainPolicy.minimum, min(owner.maximumAppGain, value))
        session?.setGain(gain)
    }

    func toggle() {
        guard canPlay, let owner, let device = owner.device, let source else { return }
        if playing {
            session?.pause()
            ticker.stop()
            phase = .paused
            return
        }
        issue = nil
        do {
            if let session {
                try session.play()
            } else {
                setGain(gain)
                let player = try makePlayer(source, device, gain)
                session = player
                outputRate = player.outputRate
                route = device
                player.onDeviceChange = { [weak self] in self?.deviceChanged() }
                player.onEnd = { [weak self] in
                    guard let self else { return }
                    if self.index + 1 < self.queue.count {
                        self.select(self.index + 1, autoplay: true)
                    } else { self.stop() }
                }
                try player.seek(to: position, playing: true)
            }
            owner.musicDidStart()
            phase = .playing
            owner.refreshOutputInfo()
            guard playing else { return }
            ticker.start(interval: 0.25) { [weak self] in self?.updatePosition() }
        } catch { fail(error) }
    }

    func seek(_ seconds: Double) {
        guard seconds.isFinite, duration > 0 else { return }
        position = min(max(0, duration - 0.01), max(0, seconds))
        do { try session?.seek(to: position, playing: playing) } catch { fail(error) }
    }

    private func updatePosition() {
        guard let session else { return }
        let next = session.position
        if ContinuousClock.now - lastRefresh >= .seconds(2), let owner, let output = owner.device {
            lastRefresh = .now
            let rate = AudioDevices.sampleRate(output)
            validate(output, rate: rate > 0 ? rate : nil)
            let format = AudioDevices.physicalOutput(output)
            if owner.physicalOutput != format { owner.physicalOutput = format }
        }
        if playing { position = next }
    }

    func verifyOutput() { session?.verifyOutput() }

    func validate(_ current: OutputDevice?, rate: Double?) {
        guard let route else { return }
        if !route.matches(current) || (rate != nil && rate != outputRate) { deviceChanged() }
        else { verifyOutput() }
    }

    private func deviceChanged() { fail(CinderError.deviceChanged) }
    private func fail(_ error: Error) {
        stop()
        issue = error.localizedDescription
    }

    func stopPlayback() {
        if busy { select(index, autoplay: false) }
        else { stop() }
    }

    private func stop() {
        generation += 1
        inspection?.cancel()
        inspection = nil
        ticker.stop()
        session?.stop()
        session = nil
        phase = source == nil ? .idle : .ready
        route = nil
        outputRate = nil
        position = 0
    }

    func close() {
        stop()
        phase = .idle
        owner = nil
        source = nil
        queue = []
        issue = nil
    }
}
