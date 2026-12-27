import AVFoundation
import XCTest
import CinderCore
@testable import CinderAudio

final class MusicPlayerTests: XCTestCase {
    @MainActor func testPlayerRendersAtOutputClockPausesAndSeeksWithoutUsingHardware() throws {
        let path = try XCTUnwrap(Bundle.module.url(forResource: "stereo-96k-239s", withExtension: "flac", subdirectory: "Fixtures")).path
        let source = try XCTUnwrap(MusicInspection.inspect([path], forPlayer: true).first)
        for rate in [48000.0, 96000, 384000] {
            let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2))
            let player = try MusicPlayer(track: source, output: nil, offline: format, gain: -30)
            defer { player.stop() }
            XCTAssertEqual(player.outputRate, rate)
            XCTAssertEqual(player.duration, 239, accuracy: 0.01)
            let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096))
            let channels = try XCTUnwrap(pcm.floatChannelData)
            try player.seek(to: 9, playing: true)
            XCTAssertEqual(player.position, 9, accuracy: 0.01)
            try player.seek(to: 0, playing: true)
            XCTAssertEqual(player.position, 0, accuracy: 0.01)
            var peak: Float = 0
            for _ in 0..<20 {
                XCTAssertEqual(try player.renderOffline(pcm), .success)
                for i in 0..<Int(pcm.frameLength) {
                    peak = max(peak, abs(channels[0][i]))
                    XCTAssertEqual(channels[1][i], 0, accuracy: 0.000001)
                }
            }
            XCTAssertGreaterThan(peak, 0)
            XCTAssertLessThan(peak, 0.04)
            XCTAssertEqual(player.position, 81920 / rate, accuracy: 0.02)
            player.pause()
            try player.seek(to: 50, playing: false)
            XCTAssertEqual(player.position, 50, accuracy: 0.01)
            try player.play()
            for _ in 0..<8 { XCTAssertEqual(try player.renderOffline(pcm), .success) }
            XCTAssertEqual(player.position, 50 + 32768 / rate, accuracy: 0.02)
            try player.seek(to: 12, playing: true)
            XCTAssertEqual(try player.renderOffline(pcm), .success)
            XCTAssertEqual(player.position, 12 + 4096 / rate, accuracy: 0.02)
            player.stop()
        }
    }

    func testHighRatePlayerDoesNotExpandBurnInFileLimit() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 192000, channels: 2))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096))
        buffer.frameLength = 4096
        for channel in 0...1 { buffer.floatChannelData?[channel].update(repeating: 0, count: 4096) }
        do {
            var settings = format.settings
            settings[AVLinearPCMIsNonInterleaved] = false
            let file = try AVAudioFile(forWriting: url, settings: settings)
            try file.write(from: buffer)
        }
        XCTAssertNotNil(MusicInspection.inspect([url.path]).first?.issue)
        let item = try XCTUnwrap(MusicInspection.inspect([url.path], forPlayer: true).first)
        XCTAssertNil(item.issue)
        XCTAssertEqual(item.sampleRate, 192000)
        XCTAssertEqual(item.pcmBitRate, 12_288_000)
    }
}
