import AVFoundation
import AudioToolbox
import Darwin
import CinderCore
import CinderDSP
import CinderPlatform

// Preparation owns the mutable buffers until the render node is installed. After
// that, only the render callback advances DSP state; controls/metrics use C atomics.
final class RenderKernel: @unchecked Sendable {
    let pointer: OpaquePointer
    convenience init(checkRate rate: Double, gain: Double, check: OutputCheck = .mono) throws {
        try self.init(checkRate: rate, gain: gain, checks: [check])
    }
    init(checkRate rate: Double, gain: Double, checks: [OutputCheck]) throws {
        try GainPolicy.validate(gain)
        let modes = checks.map(\.rawValue)
        guard (1...6).contains(modes.count),
              let pointer = cinder_create_checks(rate, GainPolicy.outputCheck(gain), modes, UInt32(modes.count)) else {
            throw CinderError.audio("Cannot prepare signal buffers.")
        }
        self.pointer = pointer
    }
    init(rate: Double, hours: Double, gain: Double, program: PlaybackProgram) throws {
        guard let pointer = cinder_create_for_program(rate, hours, gain, program.step) else {
            throw CinderError.audio("Cannot prepare signal buffers.")
        }
        self.pointer = pointer
    }
    func loadMusic(_ music: [String], rate: Double, seconds: Double) throws {
        if !music.isEmpty {
            let (left, right) = try MusicLoader.prepareOwned(music, rate: rate, measuredDuration: seconds)
            try Task.checkCancellation()
            guard cinder_music_take(pointer, left.pointer, right.pointer, UInt32(left.count)) != 0 else { throw CinderError.audio("Cannot prepare music buffer.") }
            left.transferOwnership(); right.transferOwnership()
        }
    }
    func loadPreset(_ preset: PresetMusic, rate: Double, url: URL) throws {
        let (left, right) = try PresetMusicLoader.prepareOwned(url, rate: rate, expectedSeconds: preset.loopSeconds)
        try MusicLoader.matchLevel(left, right)
        try Task.checkCancellation()
        guard cinder_music_take(pointer, left.pointer, right.pointer, UInt32(left.count)) != 0 else {
            throw CinderError.audio("Cannot prepare preset music.")
        }
        left.transferOwnership(); right.transferOwnership()
    }
    // The main mixer converts its input to the existing output format. Never
    // set the output node's hardware rate or insert work in the render callback.
    func connect(to engine: AVAudioEngine, plan: PlaybackRate) throws -> AVAudioSourceNode {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: plan.render, channels: 2) else {
            throw CinderError.audio("Unsupported output format.")
        }
        let node = makeSourceNode(format: format)
        engine.attach(node)
        try AudioEngineCompatibility.connect(node, to: engine.mainMixerNode, in: engine, format: format)
        return node
    }

    // Construct outside MainActor so the audio callback never inherits UI actor
    // isolation. Capturing the owner keeps PCM alive until the node is released.
    func makeSourceNode(format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { @Sendable [self] isSilence, timestamp, count, list in
            let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            guard buffers.count == 2,
                  buffers[0].mNumberChannels == 1, buffers[1].mNumberChannels == 1,
                  Int(buffers[0].mDataByteSize) >= Int(count) * MemoryLayout<Float>.size,
                  Int(buffers[1].mDataByteSize) >= Int(count) * MemoryLayout<Float>.size,
                  let left = buffers[0].mData, let right = buffers[1].mData else {
                for buffer in buffers { if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) } }
                isSilence.pointee = true
                return kAudioUnitErr_FormatNotSupported
            }
            isSilence.pointee = false
            let peak = cinder_render(pointer, left.assumingMemoryBound(to: Float.self), right.assumingMemoryBound(to: Float.self), count)
            let sample = timestamp.pointee.mFlags.contains(.sampleTimeValid) ? timestamp.pointee.mSampleTime : .nan
            cinder_observe_render(pointer, sample, now, count, peak)
            return noErr
        }
    }
    @MainActor func collectDiagnostics(into recorder: inout SessionRecorder, rate: Double) {
        var event = CinderRenderEvent()
        for _ in 0..<CINDER_EVENT_CAPACITY {
            guard cinder_next_event(pointer, &event) != 0 else { break }
            let kind: PlaybackEvent.Kind
            switch event.kind {
            case CINDER_JUMP: kind = .timeline
            case CINDER_DELAY: kind = .delay
            case CINDER_ZERO: kind = .silence
            default: continue
            }
            recorder.noteRender(kind, at: event.seconds, milliseconds: event.milliseconds, rate: rate)
        }
        let missed = cinder_take_overflow(pointer)
        if missed != 0 { recorder.noteOverflow(missed) }
    }
    deinit { cinder_destroy(pointer) }
}

@MainActor public final class PlaybackEngine {
    private var engine: AVAudioEngine?
    private var source: AVAudioSourceNode?
    private var kernel: RenderKernel?
    private var analyzer: OutputSpectrum?
    public private(set) var activePlan: PlaybackRate?
    private var rate: Double { activePlan?.render ?? 48000 }
    /// The stereo source format of the running session, independent of the device's nominal rate.
    public var renderSampleRate: Double? { activePlan?.render }
    private var generation = 0
    private var preparation: Task<(RenderKernel, PlaybackRate), Error>?
    private var notification: NSObjectProtocol?
    public var configurationChanged: (() -> Void)?
    public init() {}

    public func startOutputCheck(device: OutputDevice, gain: Double, check: OutputCheck = .mono) async throws {
        try await startOutputChecks(device: device, gain: gain, checks: [check])
    }

    public func startOutputChecks(device: OutputDevice, gain: Double, checks: [OutputCheck],
                                  compatibility: Bool = false, temporary: PlaybackRate.Temporary? = nil) async throws {
        try await start(device: device, requiresStereo: checks.contains(where: \.requiresStereo),
                        compatibility: compatibility, temporary: temporary) { rate, _ in
            try RenderKernel(checkRate: rate, gain: gain, checks: checks)
        }
    }

    public func start(device: OutputDevice, settings: SessionSettings, music: [String] = [], presetURL: URL? = nil,
                      offset: Double = 0, gainLimit: Double? = nil, goalDuration: Double? = nil,
                      compatibility: Bool = false, temporary: PlaybackRate.Temporary? = nil) async throws {
        try settings.validatePlayback()
        let local = settings.selectedProgram.usesMusic && settings.selectedMusicSource == .library
        try await start(device: device, compatibility: compatibility, temporary: temporary,
                        localFiles: local ? music : []) { sampleRate, seconds in
            let result = try RenderKernel(rate: sampleRate, hours: Double(settings.durationMinutes) / 60, gain: settings.gainDB, program: settings.selectedProgram)
            try Task.checkCancellation()
            if let goalDuration, cinder_end_at(result.pointer, goalDuration) == 0 { throw CinderError.invalidDuration }
            if let gainLimit, cinder_gain_limit(result.pointer, gainLimit) == 0 { throw CinderError.invalidGain }
            if settings.selectedProgram.usesMusic {
                if settings.selectedMusicSource == .preset {
                    guard let presetURL else { throw CinderError.audio("Missing bundled preset music.") }
                    try result.loadPreset(settings.selectedMusicPreset, rate: sampleRate, url: presetURL)
                } else {
                    try result.loadMusic(music, rate: sampleRate, seconds: seconds)
                }
            }
            if offset != 0, cinder_seek(result.pointer, offset) == 0 {
                throw CinderError.audio("Invalid session record.")
            }
            return result
        }
    }

    private func start(device: OutputDevice, requiresStereo: Bool = false, compatibility: Bool,
                       temporary: PlaybackRate.Temporary?, localFiles: [String] = [],
                       prepare: @Sendable @escaping (Double, Double) throws -> RenderKernel) async throws {
        shutdown()
        try AudioDevices.validate(device)
        let ticket = generation
        let candidate = AVAudioEngine()
        try AudioEngineCompatibility.selectOutput(device.id, on: candidate.outputNode)
        let output = candidate.outputNode.outputFormat(forBus: 0)
        let deviceRate = output.sampleRate
        guard PlaybackRate(device: deviceRate) != nil else { throw CinderError.audio("Unsupported device rate") }
        if let temporary, temporary.device != deviceRate { throw CinderError.deviceChanged }
        if requiresStereo, output.channelCount < 2 {
            throw CinderError.audio("This check requires stereo output.")
        }
        let task = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let seconds = try MusicLoader.duration(localFiles)
            guard let plan = PlaybackRate(device: deviceRate, compatibility: compatibility,
                                          musicSeconds: seconds, temporary: temporary) else {
                throw CinderError.audio("Unsupported device rate")
            }
            let result = try prepare(plan.render, seconds)
            try Task.checkCancellation()
            return (result, plan)
        }
        preparation = task
        defer { if generation == ticket { preparation = nil } }
        let (prepared, plan) = try await task.value
        guard generation == ticket else { throw CancellationError() }
        try AudioDevices.validate(device)
        guard candidate.outputNode.outputFormat(forBus: 0).sampleRate == plan.device else { throw CinderError.deviceChanged }
        if requiresStereo, candidate.outputNode.outputFormat(forBus: 0).channelCount < 2 { throw CinderError.deviceChanged }
        let node = try prepared.connect(to: candidate, plan: plan)
        candidate.prepare()
        guard candidate.outputNode.outputFormat(forBus: 0).sampleRate == plan.device else { throw CinderError.deviceChanged }
        try candidate.start()
        engine = candidate; source = node; kernel = prepared; activePlan = plan
        notification = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: candidate, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.generation == ticket else { return }
                self.configurationChanged?()
            }
        }
    }
    public func setGain(_ db: Double) {
        guard (try? GainPolicy.validate(db)) != nil else { return }
        if let kernel { cinder_gain(kernel.pointer, db) }
    }
    public func setBoost(_ boost: BandBoost) {
        if let kernel { cinder_boost(kernel.pointer, boost.band.rawValue, Int32(boost.db)) }
    }
    public func pause() { if let kernel { cinder_pause(kernel.pointer, 1) } }
    /// Called only after the DSP fade has acknowledged pause.
    public func suspendAfterPause() { engine?.pause() }
    public func resume() throws {
        guard let kernel, let engine else { throw CinderError.audio("No paused audio engine.") }
        _ = cinder_metrics(kernel.pointer) // Discard the peak retained before suspension.
        cinder_pause(kernel.pointer, 0)
        try engine.start()
    }
    public func stop() { if let kernel { cinder_stop(kernel.pointer) } else { shutdown() } }
    public func spectrum() -> [Float]? {
        guard let kernel else { return nil }
        if analyzer == nil { analyzer = OutputSpectrum(rate: rate) }
        return analyzer?.read(kernel.pointer)
    }
    public func clearSpectrum() { analyzer = nil }
    public func collectDiagnostics(into recorder: inout SessionRecorder) {
        kernel?.collectDiagnostics(into: &recorder, rate: rate)
    }
    public func snapshot() -> AudioSnapshot {
        guard let kernel else { return AudioSnapshot() }
        let metrics = cinder_metrics(kernel.pointer)
        var value = AudioSnapshot()
        value.elapsed = Double(metrics.frames) / rate; value.sound = Double(metrics.sound_frames) / rate
        value.peakDB = metrics.peak > 0 ? 20 * log10(Double(metrics.peak)) : -.infinity
        value.rmsDB = metrics.rms > 0 ? 20 * log10(Double(metrics.rms)) : -.infinity
        value.paused = metrics.paused != 0; value.finished = metrics.finished != 0
        return value
    }
    public func shutdown() {
        clearSpectrum()
        generation += 1
        preparation?.cancel(); preparation = nil
        if let notification { NotificationCenter.default.removeObserver(notification) }
        notification = nil
        engine?.stop()
        if let source { engine?.detach(source) }
        source = nil; engine = nil; kernel = nil; activePlan = nil
    }
}
