import AVFoundation
import CinderCore
import CinderDSP

/// A single producer owns the decoder. Only the C ring crosses into the render callback.
final class MusicStream {
    private let paths: [String]
    private let format: AVAudioFormat
    private let block: AVAudioPCMBuffer
    private var index = 0
    private var decoder: TrackDecoder?
    private var remaining: UInt64
    private var skip: UInt64

    init(paths: [String], rate: Double, offset: UInt64, remaining: UInt64) throws {
        try Task.checkCancellation()
        guard !paths.isEmpty, paths.count <= 100 else { throw CinderError.audio("Select at most 100 files.") }
        guard PlaybackRate.native.contains(rate),
              let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2),
              let block = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate / 4))
        else { throw CinderError.audio("Unsupported output format.") }
        self.format = format
        self.block = block
        self.paths = paths
        self.remaining = remaining
        self.skip = offset
        if offset > 0 {
            let lengths = try paths.map { path in
                try Task.checkCancellation()
                return try autoreleasepool { try TrackDecoder.frames(TrackDecoder.open(path), rate: rate) }
            }
            skip %= lengths.reduce(0, +)
            while skip >= lengths[index] {
                skip -= lengths[index]
                index += 1
            }
        }
    }

    var finished: Bool { remaining == 0 }

    func fill(_ kernel: OpaquePointer) throws {
        while !finished {
            try Task.checkCancellation()
            let needed = min(remaining, UInt64(block.frameCapacity))
            guard cinder_stream_space(kernel) >= needed else { return }
            try autoreleasepool {
                if decoder == nil {
                    decoder = try TrackDecoder(path: paths[index], format: format, skip: skip)
                    skip = 0
                    index = (index + 1) % paths.count
                }
                guard let track = decoder else { throw CinderError.audio("Cannot decode this file.") }
                try track.read(into: block)
                let count = min(UInt32(needed), block.frameLength)
                guard let pcm = block.floatChannelData,
                      cinder_stream_write(kernel, pcm[0], pcm[1], count) != 0 else {
                    throw CinderError.audio("Cannot prepare music buffer.")
                }
                remaining -= UInt64(count)
                if track.finished { decoder = nil }
            }
        }
    }
}

private final class TrackDecoder {
    private let file: AVAudioFile
    private let converter: AVAudioConverter
    private let input: AVAudioPCMBuffer
    private var position: UInt64
    private let length: UInt64
    private var filter = CinderMusicFilter()
    var finished: Bool { position >= length }

    static func open(_ path: String) throws -> AVAudioFile {
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
        let format = file.processingFormat
        guard file.length > 0, (1...2).contains(format.channelCount), (8000...96000).contains(format.sampleRate)
        else { throw CinderError.audio("Music must be nonempty mono/stereo, 8–96 kHz.") }
        return file
    }

    static func frames(_ file: AVAudioFile, rate: Double) throws -> UInt64 {
        let count = (Double(file.length) * rate / file.processingFormat.sampleRate).rounded()
        guard count >= 1, count < Double(UInt64.max / 100) else { throw CinderError.audio("Cannot decode this file.") }
        return UInt64(count)
    }

    init(path: String, format: AVAudioFormat, skip: UInt64) throws {
        let file = try Self.open(path)
        let rate = format.sampleRate
        length = try Self.frames(file, rate: rate)
        guard skip < length, let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 8192),
              let converter = AVAudioConverter(from: file.processingFormat, to: format) else {
            throw CinderError.audio("Cannot allocate music conversion buffers.")
        }
        self.file = file
        self.input = input
        self.converter = converter
        position = skip
        if skip > 0 {
            file.framePosition = min(file.length - 1, AVAudioFramePosition(Double(skip) * file.processingFormat.sampleRate / rate))
        }
    }

    func read(into output: AVAudioPCMBuffer) throws {
        var failure: NSError?
        var readFailure: Error?
        output.frameLength = 0
        let status = converter.convert(to: output, error: &failure) { [file, input] requested, state in
            do {
                try Task.checkCancellation()
                let available = file.length - file.framePosition
                guard available > 0 else { state.pointee = .endOfStream; return nil }
                let count = min(requested, input.frameCapacity, AVAudioFrameCount(clamping: available))
                try file.read(into: input, frameCount: count)
                state.pointee = input.frameLength > 0 ? .haveData : .endOfStream
                return input.frameLength > 0 ? input : nil
            } catch {
                readFailure = error
                state.pointee = .endOfStream
                return nil
            }
        }
        try Task.checkCancellation()
        if let readFailure { throw readFailure }
        if let failure { throw failure }
        guard status != .error, let pcm = output.floatChannelData else {
            throw CinderError.audio("Music conversion failed.")
        }
        // Converter rounding can leave one output frame at the end of a resampled file.
        if output.frameLength == 0 && status == .endOfStream && length - position == 1 {
            pcm[0][0] = 0
            pcm[1][0] = 0
            output.frameLength = 1
        }
        guard output.frameLength > 0 else { throw CinderError.audio("Music conversion failed.") }
        output.frameLength = UInt32(min(UInt64(output.frameLength), length - position))
        guard cinder_condition_music(&filter, pcm[0], pcm[1], output.frameLength, output.format.sampleRate, position, length) != 0
        else { throw CinderError.audio("Music contains invalid samples.") }
        position += UInt64(output.frameLength)
    }
}
