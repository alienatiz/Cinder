/// The output clock is read-only. Only the stereo source is configured by Cinder.
public struct PlaybackRate: Equatable, Sendable {
    public static let native = 32_000.0...384_000.0
    public static let musicFrameLimit = 32_000_000 // 256 MB of stereo Float32 PCM
    public let device: Double
    public let render: Double
    public var converted: Bool { render != device }

    /// On fast DACs the user can also request a lower source rate for this output.
    public static func offersChoice(_ rate: Double) -> Bool {
        native.contains(rate) && rate > 192_000
    }

    public init?(device: Double, compatibility: Bool = false, musicSeconds: Double = 0) {
        guard (Self.native.lowerBound...768_000).contains(device), (0...600).contains(musicSeconds) else { return nil }
        self.device = device
        var source = device
        if device > Self.native.upperBound || (compatibility && Self.offersChoice(device)) {
            source /= 2
        }
        // Keep a long local playlist within the same cache budget, including on
        // 44.1 kHz-family DACs. The mixer converts to the existing output clock.
        if source * musicSeconds > Double(Self.musicFrameLimit) {
            let base: Double = device.truncatingRemainder(dividingBy: 44100) == 0 ? 44100 : 48000
            source = base
            while source * 2 <= device && source * 2 * musicSeconds <= Double(Self.musicFrameLimit) {
                source *= 2
            }
        }
        guard Self.native.contains(source) else { return nil }
        self.render = source
    }
}
