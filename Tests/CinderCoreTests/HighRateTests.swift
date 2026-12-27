import XCTest
import AVFoundation
import CinderCore
import CinderDSP
@testable import CinderAudio

final class HighRateTests: XCTestCase {
    func testRateBoundariesMatchAcrossRenderers() throws {
        for rate in [0.0, .nan, .infinity, 31999, 32000, 192000, 352800, 384000, 384001, 768000] {
            let native = PlaybackRate.native.contains(rate)
            XCTAssertEqual((try? RenderKernel(rate: rate, hours: 1, gain: -30, program: .pink)) != nil, native)
            XCTAssertEqual((try? RenderKernel(checkRate: rate, gain: -30, checks: OutputCheck.earphoneChecks)) != nil, native)
            XCTAssertEqual(OutputSpectrum(rate: rate) != nil, native)
        }
    }

    func testHighRateLocalMusicAndPresetResampling() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48000))
        buffer.frameLength = 48000
        let channels = try XCTUnwrap(buffer.floatChannelData)
        for i in 0..<48000 {
            channels[0][i] = Float(0.05 * sin(2 * Double.pi * Double(i) / 48))
            channels[1][i] = -channels[0][i]
        }
        do { try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer) }
        for rate in [352800.0, 384000] {
            let (l, r) = try MusicLoader.prepareOwned([url.path], rate: rate)
            XCTAssertEqual(l.count, r.count)
            XCTAssertEqual(Double(l.count) / rate, 1, accuracy: 0.001)
            let (a, b) = try PresetMusicLoader.prepareOwned(url, rate: rate, expectedSeconds: 1)
            XCTAssertEqual(a.count, Int(rate))
            XCTAssertEqual(b.count, Int(rate))
            let index = Int(rate / 2 + rate / 4000)
            XCTAssertGreaterThan(abs(l[index]), 0.01)
            XCTAssertEqual(l[index], -r[index], accuracy: 0.0001)
            XCTAssertEqual(a[index], 0.05, accuracy: 0.001)
            XCTAssertEqual(a[index], -b[index], accuracy: 0.0001)
        }
    }
}
