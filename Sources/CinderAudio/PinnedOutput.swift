import AVFoundation
import CoreAudio
import CinderCore
import CinderPlatform

/// A session follows the explicitly selected audio unit, never the macOS default.
struct PinnedOutput {
    let device: OutputDevice
    let rate: Double
    let channels: AVAudioChannelCount

    func matches(id: AudioDeviceID?, rate: Double, channels: AVAudioChannelCount) -> Bool {
        id == device.id && rate == self.rate && channels == self.channels
    }

    @MainActor func validate(_ engine: AVAudioEngine) throws {
        try AudioDevices.validate(device)
        let node = engine.outputNode
        let format = node.outputFormat(forBus: 0)
        guard matches(id: AudioEngineCompatibility.currentOutput(on: node),
                      rate: format.sampleRate, channels: format.channelCount) else {
            throw CinderError.deviceChanged
        }
    }

    @MainActor func remainsValid(on engine: AVAudioEngine, suspended: Bool = false) -> Bool {
        guard engine.isRunning || suspended else { return false }
        do { try validate(engine); return true }
        catch { return false }
    }
}
