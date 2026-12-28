import CoreAudio
import CinderCore
import CinderDSP
import CinderPlatform

/// Register on the DAC itself so losing the device cannot restart this stream on the system output.
@MainActor final class StereoDeviceOutput {
    private let device: OutputDevice
    private let plan: PlaybackRate
    private let kernel: RenderKernel
    private let context: OpaquePointer
    private let proc: AudioDeviceIOProcID
    private var running = false

    nonisolated static func accepts(_ format: AudioStreamBasicDescription, plan: PlaybackRate) -> Bool {
        !plan.converted && format.mSampleRate == plan.device &&
        format.mFormatID == kAudioFormatLinearPCM && format.mFormatFlags == kAudioFormatFlagsNativeFloatPacked &&
        format.mChannelsPerFrame == 2 && format.mBitsPerChannel == 32 && format.mBytesPerFrame == 8
    }

    static func supports(_ device: OutputDevice, plan: PlaybackRate) -> Bool {
        guard device.transport == kAudioDeviceTransportTypeUSB, !plan.converted,
              AudioDevices.sampleRate(device) == plan.device else { return false }
        // A device IOProc also receives input. Keep duplex devices on the output-only engine.
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device.id, &address, 0, nil, &size) == noErr, size == 0 else { return false }
        address.mScope = kAudioObjectPropertyScopeOutput
        var stream: AudioStreamID = 0
        guard AudioObjectGetPropertyDataSize(device.id, &address, 0, nil, &size) == noErr,
              size == MemoryLayout<AudioStreamID>.size,
              AudioObjectGetPropertyData(device.id, &address, 0, nil, &size, &stream) == noErr else { return false }
        address.mSelector = kAudioStreamPropertyVirtualFormat
        address.mScope = kAudioObjectPropertyScopeGlobal
        var format = AudioStreamBasicDescription()
        size = UInt32(MemoryLayout.size(ofValue: format))
        return AudioObjectGetPropertyData(stream, &address, 0, nil, &size, &format) == noErr && accepts(format, plan: plan)
    }

    init(device: OutputDevice, plan: PlaybackRate, kernel: RenderKernel) throws {
        guard let context = cinder_device_create(kernel.pointer, device.id) else {
            throw CinderError.audio("Cannot prepare signal buffers.")
        }
        var proc: AudioDeviceIOProcID?
        guard AudioDeviceCreateIOProcID(device.id, cinder_device_proc(), UnsafeMutableRawPointer(context), &proc) == noErr,
              let proc else {
            cinder_device_destroy(context)
            throw CinderError.deviceChanged
        }
        self.device = device
        self.plan = plan
        self.kernel = kernel
        self.context = context
        self.proc = proc
    }

    var invalidBuffer: Bool { cinder_device_valid(context) == 0 }

    func validate() throws {
        try AudioDevices.validate(device)
        guard !invalidBuffer, Self.supports(device, plan: plan) else { throw CinderError.deviceChanged }
    }

    func start() throws {
        cinder_block_output(kernel.pointer, 1)
        try validate()
        guard AudioDeviceStart(device.id, proc) == noErr else { throw CinderError.deviceChanged }
        running = true
        do {
            try validate()
            cinder_block_output(kernel.pointer, 0)
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        cinder_block_output(kernel.pointer, 1)
        guard running else { return }
        AudioDeviceStop(device.id, proc)
        running = false
    }

    isolated deinit {
        stop()
        AudioDeviceDestroyIOProcID(device.id, proc)
        cinder_device_destroy(context)
    }
}
