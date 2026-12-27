import XCTest
import AVFoundation
import CinderCore
import CinderDSP
@testable import CinderAudio

final class RateConversionTests: XCTestCase {
    func testSelectionPreservesTheDeviceClockAndMusicBudget() throws {
        for device in [32000.0, 44100, 48000, 88200, 96000, 192000, 352800, 384000, 705600, 768000] {
            let plan = try XCTUnwrap(PlaybackRate(device: device))
            XCTAssertEqual(plan.render, device > 384000 ? device / 2 : device)
            XCTAssertEqual(plan.device, device)
            let reduced = try XCTUnwrap(PlaybackRate(device: device, compatibility: true))
            XCTAssertEqual(reduced.render, device > 192000 ? device / 2 : device)
            for seconds in [1.0, 60, 84, 320, 600] {
                let playlist = try XCTUnwrap(PlaybackRate(device: device, musicSeconds: seconds))
                XCTAssertLessThanOrEqual(playlist.render * seconds, Double(PlaybackRate.musicFrameLimit))
                XCTAssertLessThanOrEqual(playlist.render, device)
                XCTAssertTrue(PlaybackRate.native.contains(playlist.render))
            }
        }
        XCTAssertEqual(PlaybackRate(device: 384000, musicSeconds: 600)?.render, 48000)
        XCTAssertEqual(PlaybackRate(device: 352800, musicSeconds: 600)?.render, 44100)
        for bad in [Double.nan, .infinity, 8000, 31999, 768001] {
            XCTAssertNil(PlaybackRate(device: bad, compatibility: true))
        }
        XCTAssertNil(PlaybackRate(device: 384000, musicSeconds: 601))
    }

    func testOneRunCanOnlyReduceTheSourceWithinItsClockFamily() throws {
        XCTAssertEqual(PlaybackRate.temporaryRates(for: 352800), [44100, 88200, 176400])
        XCTAssertEqual(PlaybackRate.temporaryRates(for: 384000), [48000, 96000, 192000])
        XCTAssertEqual(PlaybackRate.temporaryRates(for: 768000), [48000, 96000, 192000, 384000])
        for device in [Double.nan, .infinity, 8000, 44100, 48000, 900000] {
            XCTAssertTrue(PlaybackRate.temporaryRates(for: device).isEmpty)
        }
        for invalid in [Double.nan, .infinity, 44100, 384000, 768000] {
            XCTAssertNil(PlaybackRate.Temporary(device: 384000, render: invalid))
        }
        let choice = try XCTUnwrap(PlaybackRate.Temporary(device: 384000, render: 96000))
        XCTAssertNil(PlaybackRate(device: 192000, temporary: choice))
        let plan = try XCTUnwrap(PlaybackRate(device: 384000, compatibility: true, temporary: choice))
        XCTAssertEqual(plan.device, 384000)
        XCTAssertEqual(plan.render, 96000)
        XCTAssertEqual(PlaybackRate(device: 384000, musicSeconds: 600, temporary: choice)?.render, 48000)
    }

    func testMixerConvertsWithoutChangingTimeOrChannelRouting() throws {
        for rate in [352800.0, 384000, 705600, 768000] {
            for source in PlaybackRate.temporaryRates(for: rate) {
                let choice = try XCTUnwrap(PlaybackRate.Temporary(device: rate, render: source))
                let plan = try XCTUnwrap(PlaybackRate(device: rate, temporary: choice))
                try verifyMixer(plan)
            }
        }
    }

    private func verifyMixer(_ plan: PlaybackRate) throws {
        let rate = plan.device
        let kernel = try RenderKernel(checkRate: plan.render, gain: -45, check: .left)
        let engine = AVAudioEngine()
        let output = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2))
        try engine.enableManualRenderingMode(.offline, format: output, maximumFrameCount: 4096)
        let node = try kernel.connect(to: engine, plan: plan)
        try AudioEngineCompatibility.connect(engine.mainMixerNode, to: engine.outputNode, in: engine, format: output)
        engine.prepare()
        try engine.start()
        defer { engine.stop() }
        XCTAssertEqual(node.outputFormat(forBus: 0).sampleRate, plan.render)
        XCTAssertEqual(engine.outputNode.outputFormat(forBus: 0).sampleRate, rate)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: output, frameCapacity: 4096))
        let pcm = try XCTUnwrap(buffer.floatChannelData)
        for _ in 0..<100 {
            XCTAssertEqual(try engine.renderOffline(4096, to: buffer), .success)
            XCTAssertEqual(buffer.frameLength, 4096)
            let left = UnsafeBufferPointer(start: pcm[0], count: 4096)
            let right = UnsafeBufferPointer(start: pcm[1], count: 4096)
            XCTAssertTrue(left.contains { abs($0) > 1e-9 })
            XCTAssertTrue(right.allSatisfy { $0 == 0 })
        }
        XCTAssertEqual(Double(cinder_metrics(kernel.pointer).frames) / plan.render, 409600 / rate, accuracy: 0.001)
    }
}
