import CoreAudio
import Foundation

/// The PCM payload reported by a single hardware stream. Padding, packet headers
/// and a wireless codec are not part of the useful sample data.
public struct PhysicalOutput: Equatable, Sendable {
    public let sampleRate: Double
    public let channels: UInt32
    public let bits: UInt32?
    public var pcmBitRate: Double? { bits.map { sampleRate * Double(channels) * Double($0) } }

    init?(_ format: AudioStreamBasicDescription) {
        guard format.mFormatID == kAudioFormatLinearPCM,
              format.mSampleRate.isFinite, format.mSampleRate > 0,
              format.mChannelsPerFrame > 0 else { return nil }
        sampleRate = format.mSampleRate
        channels = format.mChannelsPerFrame
        bits = (1...64).contains(format.mBitsPerChannel) ? format.mBitsPerChannel : nil
    }
}

extension AudioDevices {
    /// Multi-stream devices may be mapped to different channel pairs by macOS.
    /// Do not present one arbitrary stream as the selected output.
    public static func physicalOutput(_ device: OutputDevice) -> PhysicalOutput? {
        var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                  mScope: kAudioObjectPropertyScopeOutput,
                                                  mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        var stream = AudioStreamID(kAudioObjectUnknown)
        guard AudioObjectGetPropertyDataSize(device.id, &streams, 0, nil, &size) == noErr,
              size == MemoryLayout<AudioStreamID>.size,
              AudioObjectGetPropertyData(device.id, &streams, 0, nil, &size, &stream) == noErr,
              size == MemoryLayout<AudioStreamID>.size, stream != kAudioObjectUnknown else { return nil }
        var physical = AudioObjectPropertyAddress(mSelector: kAudioStreamPropertyPhysicalFormat,
                                                   mScope: kAudioObjectPropertyScopeGlobal,
                                                   mElement: kAudioObjectPropertyElementMain)
        var format = AudioStreamBasicDescription()
        size = UInt32(MemoryLayout.size(ofValue: format))
        guard AudioObjectGetPropertyData(stream, &physical, 0, nil, &size, &format) == noErr,
              size == MemoryLayout.size(ofValue: format) else { return nil }
        return PhysicalOutput(format)
    }
}
