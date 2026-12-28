import Foundation

/// The preferred distribution channel is independent of the installed binary.
public enum UpdateChannel: String, Codable, CaseIterable, Sendable {
    case beta, stable

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
        guard let channel = Self(rawValue: value == "dev" ? "beta" : value) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown update channel.")
        }
        self = channel
    }

    public static var installedDefault: Self {
        Identity.releaseChannel == "stable" ? .stable : .beta
    }
}

public struct UpdatePreferences: Codable, Equatable, Sendable {
    public var channel: UpdateChannel

    public init(channel: UpdateChannel = .installedDefault) {
        self.channel = channel
    }
}
