import XCTest
import AVFoundation
import CinderDSP
@testable import CinderAudio

func renderMusic(_ paths: [String], rate: Double, offset: Double = 0, seconds: Int = 1) throws -> ([Float], [Float]) {
    let kernel = try RenderKernel(rate: rate, hours: 9, gain: 0, program: .music)
    if offset > 0 { XCTAssertEqual(cinder_seek(kernel.pointer, offset), 1) }
    try kernel.loadMusic(paths, rate: rate)
    let stream = try XCTUnwrap(kernel.musicStream)
    var left = [Float](), right = [Float]()
    var l = [Float](repeating: 0, count: 4096), r = l
    let total = Int(rate) * seconds
    while left.count < total {
        let count = min(l.count, total - left.count)
        cinder_render(kernel.pointer, &l, &r, UInt32(count))
        try stream.fill(kernel.pointer)
        left.append(contentsOf: l.prefix(count))
        right.append(contentsOf: r.prefix(count))
    }
    XCTAssertEqual(cinder_stream_underrun(kernel.pointer), 0)
    XCTAssertEqual(cinder_metrics(kernel.pointer).frames, UInt64(offset * rate) + UInt64(total))
    return (left, right)
}

final class MusicTests: XCTestCase {
    func testInspectionReportsFLACFormatAndRejectsDSD() throws {
        let flac = try XCTUnwrap(Bundle.module.url(forResource: "stereo-96k-239s", withExtension: "flac", subdirectory: "Fixtures"))
        let item = try XCTUnwrap(MusicInspection.inspect([flac.path]).first)
        XCTAssertNil(item.issue)
        XCTAssertEqual(item.format, "FLAC")
        XCTAssertEqual(item.bits, 24)
        XCTAssertEqual(item.sampleRate, 96000)
        XCTAssertEqual(item.channels, 2)
        let dsd = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".bin")
        defer { try? FileManager.default.removeItem(at: dsd) }
        try Data("DSD ".utf8).write(to: dsd)
        let unsupported = try XCTUnwrap(MusicInspection.inspect([dsd.path]).first)
        XCTAssertEqual(unsupported.format, "DSD / DSF")
        XCTAssertNotNil(unsupported.issue)
    }
    func testLongFLACDoesNotHitFormerWorkingBufferLimit() throws {
        let files = try [239, 258].map { seconds in
            try XCTUnwrap(Bundle.module.url(forResource: "stereo-96k-\(seconds)s", withExtension: "flac", subdirectory: "Fixtures")).path
        }
        // Resume one second before the end of the fourth file, then wrap to the first.
        let (left, right) = try renderMusic(files + files, rate: 384000, offset: 993, seconds: 3)
        XCTAssertEqual(left.count, right.count)
        XCTAssertTrue(left.allSatisfy { $0.isFinite && abs($0) <= 0.50001 })
        XCTAssertTrue(right.allSatisfy { $0 == 0 })
        XCTAssertTrue(left.prefix(384000).contains { abs($0) > 0.01 })
        XCTAssertTrue(left.suffix(384000).contains { abs($0) > 0.01 })
        XCTAssertEqual(left[384000], 0, accuracy: 0.0001)
    }
    func testSingleLongFileAndReadFailureAfterPrefetch() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8000))
        buffer.frameLength = 8000
        let samples = try XCTUnwrap(buffer.floatChannelData)[0]
        for i in 0..<8000 { samples[i] = Float(sin(Double(i) * .pi / 4) * 0.1) }
        do {
            let writer = try AVAudioFile(forWriting: url, settings: format.settings)
            for _ in 0..<604 { try writer.write(from: buffer) }
        }
        let kernel = try RenderKernel(rate: 48000, hours: 1, gain: 0, program: .music)
        XCTAssertEqual(cinder_seek(kernel.pointer, 602), 1)
        try kernel.loadMusic([url.path], rate: 48000)
        try FileManager.default.removeItem(at: url)
        XCTAssertEqual(cinder_stream_space(kernel.pointer), 0)
        var l = [Float](repeating: 0, count: 24000), r = l
        cinder_render(kernel.pointer, &l, &r, 24000)
        XCTAssertTrue(l.contains { abs($0) > 0.01 })
        XCTAssertEqual(l, r)
        let worker = try XCTUnwrap(kernel.startStreaming())
        defer { worker.cancel() }
        for _ in 0..<50 where cinder_stream_underrun(kernel.pointer) == 0 {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(cinder_stream_underrun(kernel.pointer), 1)
        let frames = cinder_metrics(kernel.pointer).frames
        XCTAssertEqual(cinder_render(kernel.pointer, &l, &r, 24000), 0)
        XCTAssertEqual(cinder_metrics(kernel.pointer).frames, frames)
        XCTAssertEqual(cinder_metrics(kernel.pointer).finished, 1)
    }
    func testCycleResumesMusicAfterOneStageAndStopsAtSessionEnd() throws {
        let files = try [239, 258].map { seconds in
            try XCTUnwrap(Bundle.module.url(forResource: "stereo-96k-\(seconds)s", withExtension: "flac", subdirectory: "Fixtures")).path
        }
        let kernel = try RenderKernel(rate: 48000, hours: 9, gain: 0, program: .fullCycle)
        XCTAssertEqual(cinder_end_at(kernel.pointer, 5794.7), 1)
        XCTAssertEqual(cinder_seek(kernel.pointer, 5793.7), 1)
        try kernel.loadMusic(files, rate: 48000)
        XCTAssertTrue(try XCTUnwrap(kernel.musicStream).finished)
        XCTAssertEqual(cinder_stream_space(kernel.pointer), 48000)
        var l = [Float](repeating: 0, count: 48000), r = l
        cinder_render(kernel.pointer, &l, &r, 48000)
        let (expected, _) = try renderMusic(files, rate: 48000, offset: 993.75)
        XCTAssertTrue(l.prefix(10000).elementsEqual(expected.prefix(10000)))
        XCTAssertTrue(l.contains { abs($0) > 0.01 })
        XCTAssertEqual(cinder_stream_underrun(kernel.pointer), 0)
        XCTAssertEqual(cinder_metrics(kernel.pointer).finished, 1)
    }

    func testLinkedLevelTrimAndInvalidInput() {
        var filter = CinderMusicFilter()
        var left = (0..<12000).map { Float(sin(Double($0) * .pi / 24)) }
        var right = left.map { -$0 }
        XCTAssertEqual(cinder_condition_music(&filter, &left, &right, 12000, 48000, 0, 48000), 1)
        XCTAssertEqual(left[0], 0)
        XCTAssertEqual(left[2400], -right[2400])
        XCTAssertLessThanOrEqual(sqrt(left.reduce(0) { $0 + $1 * $1 } / 12000), 0.071)
        let trim = filter.trim
        XCTAssertEqual(cinder_condition_music(&filter, &left, &right, 12000, 48000, 12000, 48000), 1)
        XCTAssertEqual(filter.trim, trim)
        left[3] = .nan
        XCTAssertEqual(cinder_condition_music(&filter, &left, &right, 12000, 48000, 24000, 48000), 0)
    }

    func testRejectsInvalidOutputRateBeforeAllocating() {
        for rate in [0.0, .nan, .infinity, 8000] {
            XCTAssertThrowsError(try MusicStream(paths: ["a"], rate: rate, offset: 0, remaining: 1))
        }
    }
    func testCancelledPreparationDoesNotReadFiles() async {
        let task = Task.detached { () throws -> Void in
            // Synchronize cancellation without timing-sensitive sleeps.
            while !Task.isCancelled { await Task.yield() }
            _ = try MusicStream(paths: ["/nonexistent/cancelled.wav"], rate: 48000, offset: 1, remaining: 1)
        }
        task.cancel()
        do { try await task.value; XCTFail("Expected cancellation") }
        catch is CancellationError { }
        catch { XCTFail("Expected cancellation before file access: \(error)") }
    }
    func testCancelledInspectionDoesNotPublishPartialLibrary() async {
        let task = Task.detached {
            while !Task.isCancelled { await Task.yield() }
            return MusicInspection.inspect(["/nonexistent/cancelled.wav"])
        }
        task.cancel()
        let results = await task.value
        XCTAssertTrue(results.isEmpty)
    }
    func testMusicMetadataConversionAndHeadroom() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: file) }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100))
        buffer.frameLength = 44100
        let data = try XCTUnwrap(buffer.floatChannelData)
        for i in 0..<44100 { data[0][i] = Float(sin(Double(i) * 2 * .pi * 440 / 44100) * 0.2); data[1][i] = 0 }
        do { let writer = try AVAudioFile(forWriting: file, settings: format.settings); try writer.write(from: buffer) }
        let (left, right) = try renderMusic([file.path], rate: 48000)
        XCTAssertEqual(left.count, right.count)
        XCTAssertEqual(Double(left.count) / 48000, 1, accuracy: 0.02)
        XCTAssertTrue(left.allSatisfy { $0.isFinite && abs($0) <= 0.5 })
        XCTAssertTrue(right.allSatisfy { $0 == 0 })
        XCTAssertTrue(left.contains { abs($0) > 0.01 })
    }
}
