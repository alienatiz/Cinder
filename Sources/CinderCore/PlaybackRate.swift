/// The output clock is read-only. Only the stereo source is configured by Cinder.
public struct PlaybackRate: Equatable, Sendable {
    public static let native = 32_000.0...384_000.0
    public let device: Double
    public let render: Double
    public var converted: Bool { render != device }

    /// On fast DACs the user can also request a lower source rate for this output.
    public static func offersChoice(_ rate: Double) -> Bool {
        native.contains(rate) && rate > 192_000
    }

    private static func baseRate(_ device: Double) -> Double {
        device.truncatingRemainder(dividingBy: 44_100) == 0 ? 44_100 : 48_000
    }

    /// Lower rates in the same clock family, independent of the driver's advertised modes.
    public static func temporaryRates(for device: Double) -> [Double] {
        guard (native.lowerBound...768_000).contains(device) else { return [] }
        let base = baseRate(device)
        guard device.truncatingRemainder(dividingBy: base) == 0 else { return [] }
        return [base, base * 2, base * 4, base * 8].filter { $0 < device }
    }

    public struct Temporary: Equatable, Sendable {
        public let device: Double
        public let render: Double

        public init?(device: Double, render: Double) {
            guard PlaybackRate.temporaryRates(for: device).contains(render) else { return nil }
            self.device = device
            self.render = render
        }
    }

    public init?(device: Double, compatibility: Bool = false, temporary: Temporary? = nil) {
        if let temporary, temporary.device != device { return nil }
        guard (Self.native.lowerBound...768_000).contains(device) else { return nil }
        self.device = device
        let half = device > Self.native.upperBound || (compatibility && Self.offersChoice(device))
        let source = temporary?.render ?? (half ? device / 2 : device)
        guard Self.native.contains(source) else { return nil }
        self.render = source
    }
}
