import Foundation

/// Published tags and filenames follow Tools/Check-Release.py.
public struct ReleaseUpdate: Equatable, Sendable {
    public let version: String
    public let published: Date
    public let tag: String
    public let filename: String
    public let size: Int64
    public let digest: String?
    var revision: String?
    public var build: String?
    public internal(set) var archiveSize: UInt64?
    public var archive: URL { download.deletingPathExtension().appendingPathExtension("zip") }
    public var feed: URL { download.deletingPathExtension().appendingPathExtension("xml") }

    /// Tie the signed Sparkle item to the exact GitHub release the user selected.
    public func matches(archive url: URL?, size: UInt64, version: String, build: String) -> Bool {
        archiveSize == size && url == archive && self.version == version &&
            (self.build == nil || self.build == build)
    }

    public var displayVersion: String { version }
    public var page: URL { URL(string: "https://github.com/alienatiz/Cinder/releases/tag/\(tag)")! }
    public var download: URL { URL(string: "https://github.com/alienatiz/Cinder/releases/download/\(tag)/\(filename)")! }
}

public enum ReleaseStatus: Equatable, Sendable {
    case noRelease, current, incompatible, available(ReleaseUpdate)
}

public struct AppUpdateResult: Equatable, Sendable {
    /// Nil when the Beta check failed but the Stable invitation was verified.
    public let status: ReleaseStatus?
    public let stableVersion: String?

    public init(status: ReleaseStatus, stableVersion: String? = nil) {
        self.status = status
        self.stableVersion = stableVersion
    }

    fileprivate init(stableVersion: String) {
        self.status = nil
        self.stableVersion = stableVersion
    }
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
        let published_at: Date?
        let assets: [Asset]
    }

    public static let endpoint = URL(string: "https://api.github.com/repos/alienatiz/Cinder/releases?per_page=100")!
    public static let releases = URL(string: "https://github.com/alienatiz/Cinder/releases")!

    private let version: String
    private let package: String

    public init() {
        version = Identity.version
        #if arch(arm64)
        package = "arm64"
        #else
        package = "x86_64-experimental"
        #endif
    }

    init(version: String, package: String) {
        self.version = version
        self.package = package
    }

    /// A saved Stable choice may come from an older beta or a shared Apple Silicon installation.
    public func effectiveChannel(_ preference: UpdateChannel) -> UpdateChannel {
        package == "arm64" ? preference : .beta
    }

    private static func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Cinder/\(Identity.version)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url == url else { throw URLError(.badServerResponse) }
        return data
    }

    public func check(_ channel: UpdateChannel) async throws -> ReleaseStatus {
        try await check(channel) { try await Self.fetch($0) }
    }

    func check(_ channel: UpdateChannel, fetch: @Sendable (URL) async throws -> Data) async throws -> ReleaseStatus {
        let listing = try await fetch(Self.endpoint)
        return try await verifiedStatus(channel, listing: listing, fetch: fetch)
    }

    public func checkForApp(_ channel: UpdateChannel) async throws -> AppUpdateResult {
        try await checkForApp(channel) { try await Self.fetch($0) }
    }

    func checkForApp(_ channel: UpdateChannel, fetch: @Sendable (URL) async throws -> Data) async throws -> AppUpdateResult {
        let listing = try await fetch(Self.endpoint)
        guard channel == .beta, package == "arm64", version.hasPrefix("1.1.0-beta"),
              Self.bundleVersion(version) != nil else {
            return AppUpdateResult(status: try await verifiedStatus(channel, listing: listing, fetch: fetch))
        }

        // Verify both branches independently. Only Beta can supply an installable update here.
        async let invitation = stableInvitation(listing: listing, fetch: fetch)
        let status: ReleaseStatus
        do {
            status = try await verifiedStatus(.beta, listing: listing, fetch: fetch)
        } catch {
            try Task.checkCancellation()
            guard let version = await invitation else { throw error }
            try Task.checkCancellation()
            return AppUpdateResult(stableVersion: version)
        }
        let version = await invitation
        try Task.checkCancellation()
        return AppUpdateResult(status: status, stableVersion: version)
    }

    private func stableInvitation(listing: Data, fetch: @Sendable (URL) async throws -> Data) async -> String? {
        guard case .available(let release) = try? await verifiedStatus(.stable, listing: listing, fetch: fetch),
              release.version.hasPrefix("1.") else { return nil }
        return release.version
    }

    private func verifiedStatus(_ channel: UpdateChannel, listing: Data,
                                fetch: @Sendable (URL) async throws -> Data) async throws -> ReleaseStatus {
        struct Comparison: Decodable {
            struct Commit: Decodable { let sha: String }
            let base_commit, merge_base_commit: Commit
        }
        let branch = channel == .stable ? "main" : "beta"
        var excluded = Set<String>()
        while true {
            try Task.checkCancellation()
            let result = try status(listing, channel: channel, excluding: excluded)
            guard case .available(let release) = result else { return result }
            // A published tag must still point to a commit on the selected branch.
            let path = "https://api.github.com/repos/alienatiz/Cinder/compare/\(release.tag)...\(branch)?per_page=1"
            guard let url = URL(string: path) else { throw URLError(.badURL) }
            let comparison = try JSONDecoder().decode(Comparison.self, from: await fetch(url))
            let sha = comparison.base_commit.sha
            guard sha.count == 40, sha.allSatisfy(\.isHexDigit) else { throw URLError(.badServerResponse) }
            if sha == comparison.merge_base_commit.sha && (release.revision == nil || release.revision == sha) {
                return result
            }
            excluded.insert(release.tag)
        }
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

    // Older clients need test-<version>-<sha> through 1.1.0-beta0.
    private static func publicVersion(_ entry: Entry, channel: UpdateChannel) -> String? {
        let tag = entry.tag_name
        switch channel {
        case .stable:
            guard !entry.prerelease else { return nil }
            let version: String
            if tag.hasPrefix("v") { version = String(tag.dropFirst()) }
            else if tag.hasSuffix("-stable") { version = String(tag.dropLast("-stable".count)) }
            else { version = tag }
            return version.contains("-") ? nil : version
        case .beta:
            let sha = entry.target_commitish
            guard entry.prerelease, sha.utf8.count == 40,
                  sha.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
                  tag.contains("-beta") else { return nil }
            guard tag.hasPrefix("test-") else { return tag }
            let suffix = "-\(sha.prefix(7))"
            guard tag.hasSuffix(suffix) else { return nil }
            return String(tag.dropFirst("test-".count).dropLast(suffix.count))
        }
    }

    func status(_ data: Data, channel: UpdateChannel, excluding: Set<String> = []) throws -> ReleaseStatus {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let entries = try decoder.decode([Entry].self, from: data)
        var latest: (entry: Entry, version: String, build: String)?
        for entry in entries where !entry.draft && entry.published_at != nil {
            guard !excluding.contains(entry.tag_name),
                  let remote = Self.publicVersion(entry, channel: channel),
                  let number = Self.bundleVersion(remote) else { continue }
            if let latest, number.compare(latest.build, options: .numeric) != .orderedDescending { continue }
            latest = (entry, remote, number)
        }
        guard let (entry, remote, number) = latest, let published = entry.published_at else { return .noRelease }
        if let installed = Self.bundleVersion(version) {
            guard number.compare(installed, options: .numeric) == .orderedDescending else { return .current }
        } else {
            let base = String(version.prefix { $0 != "-" })
            guard version.hasSuffix("-dev"), remote.compare(base, options: .numeric) != .orderedAscending else { return .current }
        }
        let arch = package == "x86_64-experimental" ? "x86_64" : package
        guard arch == "arm64" || (channel == .beta && arch == "x86_64") else { return .incompatible }
        let legacy = channel == .stable
            ? "Cinder-v\(remote)-\(package).dmg"
            : "Cinder-staging-\(remote)-\(entry.target_commitish.prefix(7))-\(package).dmg"
        func uploaded(_ name: String) -> Entry.Asset? {
            entry.assets.first { $0.name == name && $0.state == "uploaded" && $0.size > 0 }
        }
        guard let asset = uploaded("Cinder-\(remote)-\(arch).dmg") ?? uploaded(legacy) else { return .incompatible }
        // The signed feed must reference the ZIP with the same stem as the chosen DMG.
        var update = ReleaseUpdate(version: remote, published: published, tag: entry.tag_name,
                                   filename: asset.name, size: asset.size, digest: asset.digest,
                                   revision: channel == .stable ? nil : entry.target_commitish, build: number)
        if uploaded(update.feed.lastPathComponent) != nil, let zip = uploaded(update.archive.lastPathComponent) {
            update.archiveSize = UInt64(zip.size)
        }
        return .available(update)
    }
}
