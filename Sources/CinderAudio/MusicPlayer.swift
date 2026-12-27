import AVFoundation
import CinderCore
import CinderPlatform

/// File-backed playback. The player node reads the source incrementally. The
/// mixer converts to the selected output clock and never edits the device.
@MainActor public final class MusicPlayer {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let file: AVAudioFile
    private let device: OutputDevice?
    private var notification: NSObjectProtocol?
    private var segment = 0
    private var startFrame: AVAudioFramePosition = 0
    private var lastPosition = 0.0
    private let rate: Double
    public let outputRate: Double
    public let duration: Double
    public var onEnd: (() -> Void)?
    public var onDeviceChange: (() -> Void)?

    public convenience init(track: MusicInspection, output: OutputDevice, gain: Double) throws {
        try self.init(track: track, output: output, offline: nil, gain: gain)
    }

    init(track: MusicInspection, output: OutputDevice?, offline: AVAudioFormat?, gain: Double) throws {
        try GainPolicy.validate(gain)
        guard track.issue == nil else { throw CinderError.audio("Cannot decode this file.") }
        file = try AVAudioFile(forReading: URL(fileURLWithPath: track.path))
        rate = file.processingFormat.sampleRate
        guard rate == track.sampleRate, (8000...384000).contains(rate),
              file.processingFormat.channelCount == track.channels, (1...2).contains(track.channels),
              (1...Int64(UInt32.max)).contains(file.length) else {
            throw CinderError.audio("Unsupported player file")
        }
        duration = Double(file.length) / rate
        device = output
        if let output {
            try AudioDevices.validate(output)
            try AudioEngineCompatibility.selectOutput(output.id, on: engine.outputNode)
        } else if let offline {
            try engine.enableManualRenderingMode(.offline, format: offline, maximumFrameCount: 4096)
        } else { throw CinderError.noDevice }
        let actual = engine.outputNode.outputFormat(forBus: 0)
        guard PlaybackRate(device: actual.sampleRate) != nil, actual.channelCount >= 2 else {
            throw CinderError.audio("Unsupported device rate")
        }
        outputRate = actual.sampleRate
        engine.attach(node)
        try AudioEngineCompatibility.connect(node, to: engine.mainMixerNode, in: engine, format: file.processingFormat)
        if let offline {
            try AudioEngineCompatibility.connect(engine.mainMixerNode, to: engine.outputNode, in: engine, format: offline)
        }
        setGain(gain)
        engine.prepare()
        try validateRoute()
        if output != nil {
            notification = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                                                                   object: engine, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.notification != nil else { return }
                    self.onDeviceChange?()
                }
            }
        }
    }

    private func validateRoute() throws {
        guard let device else { return }
        try AudioDevices.validate(device)
        guard engine.outputNode.outputFormat(forBus: 0).sampleRate == outputRate,
              AudioEngineCompatibility.currentOutput(on: engine.outputNode) == device.id else {
            throw CinderError.deviceChanged
        }
    }

    public var position: Double {
        // AVAudioPlayerNode can return a timestamp with neither field valid before
        // the first render. Passing that timestamp back to AVFAudio raises an exception.
        guard let render = node.lastRenderTime, render.isSampleTimeValid || render.isHostTimeValid,
              let time = node.playerTime(forNodeTime: render), time.isSampleTimeValid else { return lastPosition }
        lastPosition = min(duration, Double(startFrame + max(0, time.sampleTime)) / rate)
        return lastPosition
    }

    public func setGain(_ db: Double) {
        guard (try? GainPolicy.validate(db)) != nil else { return }
        node.volume = Float(pow(10, db / 20))
    }

    public func seek(to seconds: Double, playing: Bool) throws {
        guard seconds.isFinite else { return }
        segment += 1
        let ticket = segment
        node.stop()
        startFrame = min(file.length - 1, Int64(max(0, min(seconds, duration)) * rate))
        lastPosition = Double(startFrame) / rate
        node.scheduleSegment(file, startingFrame: startFrame, frameCount: UInt32(file.length - startFrame),
                             at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.segment == ticket else { return }
                self.onEnd?()
            }
        }
        if playing { try play() }
    }

    public func play() throws {
        try validateRoute()
        if !engine.isRunning { try engine.start() }
        try validateRoute()
        if #available(macOS 27.0, *) { try node.playAudio() } else { node.play() }
    }

    public func pause() { node.pause() }

    public func stop() {
        segment += 1
        if let notification { NotificationCenter.default.removeObserver(notification) }
        notification = nil
        node.stop()
        engine.stop()
    }

    func renderOffline(_ buffer: AVAudioPCMBuffer) throws -> AVAudioEngineManualRenderingStatus {
        try engine.renderOffline(buffer.frameCapacity, to: buffer)
    }
}
