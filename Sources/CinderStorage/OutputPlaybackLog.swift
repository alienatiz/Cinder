import Foundation
import CinderCore

/// A local observation is scoped to one Core Audio UID and an actual source/output pair.
public struct OutputPlaybackLog: Codable, Equatable, Sendable {
    public struct Entry: Codable, Hashable, Sendable {
        public let uid: String
        public let device: Double
        public let render: Double
        public let date: Date
        public let seconds: Double
        public let check: Bool
        public let flagged: Bool

        fileprivate var valid: Bool {
            (1...4096).contains(uid.utf8.count) && PlaybackRate(device: device) != nil &&
                PlaybackRate.native.contains(render) && render <= device &&
                (5...3_600_001).contains(seconds) && date.timeIntervalSince1970.isFinite
        }
    }

    public private(set) var entries: [Entry] = []
    public init() {}

    public mutating func record(uid: String, plan: PlaybackRate, seconds: Double, check: Bool,
                                flagged: Bool, date: Date = Date()) {
        let entry = Entry(uid: uid, device: plan.device, render: plan.render, date: date,
                          seconds: seconds, check: check, flagged: flagged)
        guard entry.valid else { return }
        entries.removeAll { $0.uid == uid && $0.device == plan.device && $0.render == plan.render }
        entries.insert(entry, at: 0)
        if entries.count > 100 { entries.removeLast() }
    }

    public mutating func clear(uid: String) { entries.removeAll { $0.uid == uid } }

    private static func url(_ directory: URL) -> URL {
        directory.appendingPathComponent("swift-output-checks-v1.json")
    }

    public static func load(from directory: URL) throws -> Self {
        let file = url(directory)
        guard FileManager.default.fileExists(atPath: file.path) else { return Self() }
        guard (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max) <= 512_000 else {
            throw CocoaError(.fileReadTooLarge)
        }
        let log = try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
        guard log.entries.count <= 100, log.entries.allSatisfy(\.valid) else { throw CocoaError(.fileReadCorruptFile) }
        return log
    }

    public func save(to directory: URL) throws {
        let data = try JSONEncoder().encode(self)
        guard data.count <= 512_000 else { throw CocoaError(.fileWriteOutOfSpace) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: Self.url(directory), options: .atomic)
    }
}
