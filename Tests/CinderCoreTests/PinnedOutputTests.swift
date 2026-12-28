import XCTest
import CoreAudio
import CinderCore
import CinderDSP
@testable import CinderPlatform
@testable import CinderAudio

final class PinnedOutputTests: XCTestCase {
    private let dac = OutputDevice(id: 10, uid: "dac", name: "DAC", transport: 0)

    func testBlockedOutputClearsBothChannelsWithoutAdvancingPlayback() throws {
        let kernel = try RenderKernel(checkRate: 48000, gain: -30)
        var left = [Float](repeating: 1, count: 1024)
        var right = left
        for _ in 0..<2 {
            cinder_block_output(kernel.pointer, 1)
            let before = cinder_metrics(kernel.pointer).frames
            XCTAssertEqual(cinder_render(kernel.pointer, &left, &right, 1024), 0)
            XCTAssertTrue(left.allSatisfy { $0 == 0 } && right.allSatisfy { $0 == 0 })
            XCTAssertEqual(cinder_metrics(kernel.pointer).frames, before)
            cinder_block_output(kernel.pointer, 0)
            XCTAssertGreaterThan(cinder_render(kernel.pointer, &left, &right, 1024), 0)
            XCTAssertEqual(cinder_metrics(kernel.pointer).frames, before + 1024)
        }
    }

    func testDirectOutputRequiresNativeInterleavedStereo() throws {
        let plan = try XCTUnwrap(PlaybackRate(device: 384000))
        let converted = try XCTUnwrap(PlaybackRate(device: 384000, compatibility: true))
        var format = AudioStreamBasicDescription(mSampleRate: 384000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagsNativeFloatPacked, mBytesPerPacket: 8, mFramesPerPacket: 1,
            mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        XCTAssertTrue(StereoDeviceOutput.accepts(format, plan: plan))
        XCTAssertFalse(StereoDeviceOutput.accepts(format, plan: converted))
        format.mSampleRate = 48000
        XCTAssertFalse(StereoDeviceOutput.accepts(format, plan: plan))
        format.mSampleRate = 384000
        format.mChannelsPerFrame = 1
        XCTAssertFalse(StereoDeviceOutput.accepts(format, plan: plan))
        format.mChannelsPerFrame = 2
        format.mFormatFlags |= kAudioFormatFlagIsNonInterleaved
        XCTAssertFalse(StereoDeviceOutput.accepts(format, plan: plan))
    }

    func testDeviceCallbackStopsOnAReplacedDeviceOrInvalidLayout() throws {
        for replaceDevice in [true, false] {
            let kernel = try RenderKernel(checkRate: 384000, gain: -60, check: .left)
            let output = try XCTUnwrap(cinder_device_create(kernel.pointer, dac.id))
            defer { cinder_device_destroy(output) }
            var time = AudioTimeStamp()
            var samples = [Float](repeating: 1, count: 2051 * 2)
            func render(_ device: AudioDeviceID, channels: UInt32 = 2) {
                samples.withUnsafeMutableBytes { data in
                    let audio = AudioBuffer(mNumberChannels: channels, mDataByteSize: UInt32(data.count), mData: data.baseAddress)
                    var buffers = AudioBufferList(mNumberBuffers: 1, mBuffers: audio)
                    var input = AudioBufferList()
                    withUnsafePointer(to: &time) { stamp in
                        _ = cinder_device_render(device, stamp, &input, stamp, &buffers, stamp, UnsafeMutableRawPointer(output))
                    }
                }
            }
            render(dac.id)
            XCTAssertTrue(stride(from: 0, to: samples.count, by: 2).contains { samples[$0] != 0 })
            XCTAssertTrue(stride(from: 1, to: samples.count, by: 2).allSatisfy { samples[$0] == 0 })
            XCTAssertEqual(cinder_metrics(kernel.pointer).frames, 2051)
            render(replaceDevice ? 2 : dac.id, channels: replaceDevice ? 2 : 1)
            XCTAssertEqual(cinder_device_valid(output), 0)
            XCTAssertTrue(samples.allSatisfy { $0 == 0 })
            render(dac.id)
            XCTAssertTrue(samples.allSatisfy { $0 == 0 })
            XCTAssertEqual(cinder_metrics(kernel.pointer).frames, 2051)
        }
    }

    func testDeviceIdentityIgnoresRenameAndListOrderButRejectsReattachment() {
        let speaker = OutputDevice(id: 2, uid: "internal", name: "Speakers", transport: 0)
        let renamed = OutputDevice(id: 10, uid: "dac", name: "Headphones", transport: 0)
        XCTAssertTrue([speaker, renamed].contains(where: dac.matches))
        XCTAssertFalse(dac.matches(speaker))
        XCTAssertFalse(dac.matches(OutputDevice(id: 10, uid: "other", name: "DAC", transport: 0)))
        XCTAssertFalse(dac.matches(OutputDevice(id: 20, uid: "dac", name: "DAC", transport: 0)))
        XCTAssertFalse(dac.matches(nil))
    }

    func testOnlyTheSelectedOutputAndItsOriginalFormatCanContinue() {
        let pin = PinnedOutput(device: dac, rate: 384000, channels: 2)
        XCTAssertTrue(pin.matches(id: 10, rate: 384000, channels: 2))
        XCTAssertFalse(pin.matches(id: 2, rate: 384000, channels: 2))
        XCTAssertFalse(pin.matches(id: nil, rate: 384000, channels: 2))
        XCTAssertFalse(pin.matches(id: 10, rate: 48000, channels: 2))
        XCTAssertFalse(pin.matches(id: 10, rate: 384000, channels: 1))
    }
}
