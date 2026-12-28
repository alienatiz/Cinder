import XCTest
@testable import CinderCore

final class ReleaseLookupTests: XCTestCase {
    private func entry(_ version: String = "1.0.0", sha: String? = "bbbbbbb", date: Int = 20,
                       package: String = "arm64", draft: Bool = false, build: String? = nil) -> [String: Any] {
        let number = build.map { $0 + "-" } ?? ""
        let tag = sha.map { "test-\(version)-dev-\(number)\($0)" } ?? "v\(version)"
        let prefix = sha.map { "Cinder-staging-\(version)-dev-\($0)" } ?? "Cinder-v\(version)"
        return ["tag_name": tag, "target_commitish": sha.map { $0 + String(repeating: "0", count: 33) } ?? "main",
                "prerelease": sha != nil, "draft": draft, "created_at": "2026-11-\(date)T00:00:00Z",
                "published_at": "2026-11-25T01:00:00Z",
                "assets": [["name": "\(prefix)-\(package).dmg", "state": "uploaded", "size": 123]]]
    }

    private func check(_ items: [[String: Any]], _ channel: UpdateChannel = .dev,
                       version: String = "1.0.0-dev", package: String = "arm64") throws -> ReleaseStatus {
        let lookup = ReleaseLookup(version: version, revision: String(repeating: "a", count: 7) + String(repeating: "0", count: 33),
                                   timestamp: ISO8601DateFormatter().date(from: "2026-11-15T00:00:00Z"),
                                   package: package, build: "5.3.0")
        return try lookup.status(JSONSerialization.data(withJSONObject: items), channel: channel)
    }

    func testDirectUpgradeAcrossDevelopmentSeriesUsesTheLatestCompleteApp() throws {
        for package in ["arm64", "x86_64-experimental"] {
            let stem = "Cinder-staging-1.1.0-dev-ccccccc-\(package)"
            var next = entry("1.1.0", sha: "ccccccc", package: package, build: "5.6.0")
            next["assets"] = ["dmg", "xml", "zip"].map {
                ["name": "\(stem).\($0)", "state": "uploaded", "size": 4200] as [String: Any]
            }
            let previous = entry(package: package, build: "5.5.0")
            let listing = try JSONSerialization.data(withJSONObject: [previous, next])
            for build in ["5.4.0", "5.5.0"] {
                let lookup = ReleaseLookup(version: "1.0.0-dev", revision: "older", timestamp: nil,
                                           package: package, build: build)
                guard case let .available(update) = try lookup.status(listing, channel: .dev) else {
                    return XCTFail("Expected an upgrade from \(build)")
                }
                XCTAssertEqual(update.displayVersion, "1.1.0-dev (5.6.0)")
                XCTAssertEqual(update.filename, stem + ".dmg")
                XCTAssertEqual(update.archive.lastPathComponent, stem + ".zip")
                XCTAssertEqual(update.archiveSize, 4200)
            }
        }
    }

    func testOnlyMatchingUploadedFeedAndArchiveOfferInstallation() throws {
        for package in ["arm64", "x86_64-experimental"] {
            var listing = entry(package: package, build: "5.5.0")
            let stem = "Cinder-staging-1.0.0-dev-bbbbbbb-\(package)"
            let assets = try XCTUnwrap(listing["assets"] as? [[String: Any]])
            let zip: [String: Any] = ["name": stem + ".zip", "state": "uploaded", "size": 4200]
            let feed: [String: Any] = ["name": stem + ".xml", "state": "uploaded", "size": 450]
            for missing in [[], [zip], [feed], [zip, ["name": "other.xml", "state": "uploaded", "size": 1]],
                            [feed, ["name": stem + ".zip", "state": "new", "size": 4200]]] {
                listing["assets"] = assets + missing
                guard case .available(let update) = try check([listing], package: package) else { return XCTFail() }
                XCTAssertNil(update.archiveSize)
            }
            listing["assets"] = assets + [zip, feed]
            guard case .available(let update) = try check([listing], package: package) else { return XCTFail() }
            XCTAssertEqual(update.feed.lastPathComponent, stem + ".xml")
            XCTAssertTrue(update.matches(archive: update.archive, size: 4200, version: "1.0.0-dev", build: "5.5.0"))
            XCTAssertFalse(update.matches(archive: update.download, size: 4200, version: "1.0.0-dev", build: "5.5.0"))
            XCTAssertFalse(update.matches(archive: update.archive, size: 4200, version: "1.0.0-dev", build: "5.6.0"))
            XCTAssertFalse(update.matches(archive: update.archive, size: 1, version: "1.0.0-dev", build: "5.5.0"))
        }
    }

    func testSamePublicVersionUsesSourceOrderAndExactPackage() throws {
        let result = try check([entry(sha: "ccccccc", date: 11), entry(), entry("2.0.0", draft: true), entry("3.0.0", sha: nil)])
        guard case .available(let update) = result else { return XCTFail() }
        XCTAssertEqual(update.version, "1.0.0-dev")
        XCTAssertEqual(update.download.absoluteString, "https://github.com/alienatiz/Cinder/releases/download/test-1.0.0-dev-bbbbbbb/Cinder-staging-1.0.0-dev-bbbbbbb-arm64.dmg")
        XCTAssertEqual(try check([entry(sha: "aaaaaaa")]), .current)
        XCTAssertEqual(try check([entry(date: 10)]), .current)
        XCTAssertEqual(try check([entry(date: 15)]), .current)
        XCTAssertEqual(try check([entry()], version: "1.0.0"), .current)
        XCTAssertEqual(try check([entry("0.9.9")]), .current)
    }

    func testBundleBuildOrderWinsOverDateAndLegacyTags() throws {
        XCTAssertEqual(Identity.displayVersion, "\(Identity.version) (\(Identity.build))")
        XCTAssertEqual(try check([entry(build: "5.2.0")]), .current)
        XCTAssertEqual(try check([entry(build: "5.3.0")]), .current)
        let releases = [entry(date: 21), entry(build: "5.9.0"), entry(sha: "ddddddd", date: 10, build: "5.10.0")]
        guard case .available(let update) = try check(releases) else { return XCTFail() }
        XCTAssertEqual(update.displayVersion, "1.0.0-dev (5.10.0)")
        XCTAssertEqual(update.filename, "Cinder-staging-1.0.0-dev-ddddddd-arm64.dmg")
        XCTAssertEqual(try check([entry(build: "5.10")]), .noRelease)
    }

    func testStableIsSeparateAndUsesNumericOrdering() throws {
        XCTAssertEqual(try check([entry(), entry(sha: nil, draft: true)], .stable), .noRelease)
        XCTAssertEqual(try check([entry(sha: nil)], .stable, version: "1.0.0"), .current)
        guard case .available(let stable) = try check([entry(sha: nil)], .stable) else { return XCTFail() }
        XCTAssertEqual(stable.filename, "Cinder-v1.0.0-arm64.dmg")
        guard case .available(let next) = try check([entry("1.2.0", sha: nil), entry("1.10.0", sha: nil)], .stable)
        else { return XCTFail() }
        XCTAssertEqual(next.version, "1.10.0")
    }

    func testRejectsForeignTagsUnpublishedAndWrongArchitecture() throws {
        var bad = entry()
        bad["tag_name"] = "test-1.0.0-dev-bbbbbbb/other"
        var mismatch = entry()
        mismatch["target_commitish"] = "dev"
        var unpublished = entry()
        unpublished["published_at"] = NSNull()
        XCTAssertEqual(try check([bad, mismatch, unpublished]), .noRelease)
        XCTAssertEqual(try check([entry(package: "x86_64-experimental")]), .incompatible)
        XCTAssertEqual(try check([entry()], package: "x86_64-experimental"), .incompatible)
        XCTAssertThrowsError(try ReleaseLookup().status(Data("{}".utf8), channel: .dev))
    }
}
