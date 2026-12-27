/// The output clock is read-only. Only the stereo source is configured by Cinder.
public struct PlaybackRate: Equatable, Sendable {
    public static let native = 32_000.0...384_000.0
    public let device: Double
    public let render: Double

    public init?(device: Double) {
        guard Self.native.contains(device) else { return nil }
        self.device = device
        self.render = device
    }
}
