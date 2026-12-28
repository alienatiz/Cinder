import Foundation

/// Published tags and filenames follow Tools/Check-Release.py.
public struct ReleaseUpdate: Equatable, Sendable {
    public let version: String
    public let published: Date
    public let tag: String
    public let filename: String
    public let size: Int64
    public let digest: String?
    public var build: String?
    public internal(set) var archiveSize: UInt64?
    public var archive: URL { download.deletingPathExtension().appendingPathExtension("zip") }
    public var feed: URL { download.deletingPathExtension().appendingPathExtension("xml") }

    /// Tie the signed Sparkle item to the exact GitHub release the user selected.
    public func matches(archive url: URL?, size: UInt64, version: String, build: String) -> Bool {
        archiveSize == size && url == archive && self.version == version &&
            (self.build == nil || self.build == build)
    }

    public var displayVersion: String {
        if version.hasSuffix("-dev"), let build { return "\(version) (\(build))" }
        return version
    }
    public var page: URL { URL(string: "https://github.com/alienatiz/Cinder/releases/tag/\(tag)")! }
    public var download: URL { URL(string: "https://github.com/alienatiz/Cinder/releases/download/\(tag)/\(filename)")! }
}

public enum ReleaseStatus: Equatable, Sendable {
    case noRelease, current, incompatible, available(ReleaseUpdate)
}

public struct ReleaseLookup: Sendable {
    private struct Entry: Decodable {
        struct Asset: Decodable {
            let name, state: String
            let size: Int64
            let digest: String?
        }
        let tag_name, target_commitish: String
        let draft, prerelease: Bool
        let created_at: Date
        let published_at: Date?
        let assets: [Asset]
    }

    public static let endpoint = URL(string: "https://api.github.com/repos/alienatiz/Cinder/releases?per_page=100")!
    public static let releases = URL(string: "https://github.com/alienatiz/Cinder/releases")!

    private let version: String
    private let build: String
    private let revision: String
    private let timestamp: Date?
    private let package: String

    public init() {
        let info = Bundle.main.infoDictionary
        version = Identity.version
        build = Identity.build
        revision = info?["CinderSourceRevision"] as? String ?? ""
        timestamp = (info?["CinderSourceTimestamp"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        #if arch(arm64)
        package = "arm64"
        #else
        package = "x86_64-experimental"
        #endif
    }

    init(version: String, revision: String, timestamp: Date?, package: String, build: String = Identity.build) {
        self.version = version
        self.build = build
        self.revision = revision
        self.timestamp = timestamp
        self.package = package
    }

    public func check(_ channel: UpdateChannel) async throws -> ReleaseStatus {
        var request = URLRequest(url: Self.endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Cinder/\(Identity.version)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url == Self.endpoint else { throw URLError(.badServerResponse) }
        return try status(data, channel: channel)
    }

    // Release tooling uses the same mapping for app, widget, installer and signed feed.
    static func bundleVersion(_ version: String) -> String? {
        let parts = version.components(separatedBy: "-")
        let base = parts[0].components(separatedBy: ".")
        let numbers = base.compactMap { Int($0) }
        guard numbers.count == 3, numbers.map({ String($0) }) == base,
              (1...99).contains(numbers[0]), (0...99).contains(numbers[1]),
              (0...99).contains(numbers[2]) else { return nil }
        let stage: Int
        if parts.count == 1 {
            stage = 99
        } else {
            guard parts.count == 2, parts[1].hasPrefix("beta") else { return nil }
            let suffix = parts[1].dropFirst(4)
            if suffix.isEmpty { stage = 0 }
            else if let index = Int(suffix), (0...97).contains(index), String(index) == suffix { stage = index + 1 }
            else { return nil }
        }
        return "\(numbers[0] * 100 + numbers[1]).\(numbers[2]).\(stage)"
    }

    public func status(_ data: Data, channel: UpdateChannel) throws -> ReleaseStatus {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let entries = try decoder.decode([Entry].self, from: data)
        let pattern = channel == .stable
            ? #"^v([0-9]+\.[0-9]+\.[0-9]+)$"#
            : #"^test-([0-9]+\.[0-9]+\.[0-9]+)-(?:dev-(?:([0-9]+\.[0-9]+\.[0-9]+)-)?|(beta(?:0|[1-9][0-9]?)?)-)[a-f0-9]{7}$"#
        let regex = try NSRegularExpression(pattern: pattern)
        typealias Candidate = (entry: Entry, base: String, version: String, build: String?)
        var candidates: [Candidate] = []
        for entry in entries where !entry.draft && entry.published_at != nil && entry.prerelease == (channel != .stable) {
            let tag = entry.tag_name
            let range = NSRange(tag.startIndex..., in: tag)
            guard let match = regex.firstMatch(in: tag, range: range), match.range == range,
                  let baseRange = Range(match.range(at: 1), in: tag) else { continue }
            let base = String(tag[baseRange])
            if channel == .stable {
                candidates.append((entry, base, base, Self.bundleVersion(base)))
                continue
            }
            guard entry.target_commitish.count == 40, entry.target_commitish.hasPrefix(tag.suffix(7)),
                  entry.target_commitish.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
            else { continue }
            if let suffix = Range(match.range(at: 3), in: tag) {
                let remote = "\(base)-\(tag[suffix])"
                guard let number = Self.bundleVersion(remote) else { continue }
                candidates.append((entry, base, remote, number))
            } else {
                let number = Range(match.range(at: 2), in: tag).map { String(tag[$0]) }
                candidates.append((entry, base, "\(base)-dev", number))
            }
        }
        guard let (entry, base, remote, number) = candidates.max(by: {
            if $0.base != $1.base { return $0.base.compare($1.base, options: .numeric) == .orderedAscending }
            if $0.version.hasSuffix("-dev") != $1.version.hasSuffix("-dev") { return $0.version.hasSuffix("-dev") }
            if $0.build != $1.build {
                return ($0.build ?? "").compare($1.build ?? "", options: .numeric) == .orderedAscending
            }
            return $0.entry.created_at < $1.entry.created_at
        }), let published = entry.published_at else { return .noRelease }

        let installed = String(version.prefix { $0 != "-" })
        let comparison = base.compare(installed, options: .numeric)
        if comparison == .orderedAscending { return .current }
        if comparison == .orderedSame {
            guard version != installed else { return .current }
            if channel != .stable {
                guard entry.target_commitish != revision else { return .current }
                if let installedBuild = Self.bundleVersion(version) {
                    guard !remote.hasSuffix("-dev"), let number,
                          number.compare(installedBuild, options: .numeric) == .orderedDescending else { return .current }
                } else if let number {
                    guard number.compare(build, options: .numeric) == .orderedDescending else { return .current }
                } else {
                    guard let timestamp, entry.created_at > timestamp else { return .current }
                }
            }
        }
        let filename = channel == .stable
            ? "Cinder-v\(base)-\(package).dmg"
            : "Cinder-staging-\(remote)-\(entry.tag_name.suffix(7))-\(package).dmg"
        guard let asset = entry.assets.first(where: { $0.name == filename && $0.state == "uploaded" && $0.size > 0 })
        else { return .incompatible }
        var update = ReleaseUpdate(version: remote, published: published, tag: entry.tag_name,
                                   filename: filename, size: asset.size, digest: asset.digest, build: number)
        func uploaded(_ url: URL) -> Entry.Asset? {
            entry.assets.first { $0.name == url.lastPathComponent && $0.state == "uploaded" && $0.size > 0 }
        }
        if channel == .stable || number != nil, uploaded(update.feed) != nil, let zip = uploaded(update.archive) {
            update.archiveSize = UInt64(zip.size)
        }
        return .available(update)
    }
}
