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

    func testMixerConvertsWithoutChangingTimeOrChannelRouting() throws {
        for rate in [352800.0, 384000, 705600, 768000] {
            let plan = try XCTUnwrap(PlaybackRate(device: rate, compatibility: true))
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
}
