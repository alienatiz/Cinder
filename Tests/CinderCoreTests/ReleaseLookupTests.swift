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

    private func check(_ items: [[String: Any]], _ channel: UpdateChannel = .beta,
                       version: String = "1.0.0-dev", package: String = "arm64") throws -> ReleaseStatus {
        let lookup = ReleaseLookup(version: version, package: package)
        return try lookup.status(JSONSerialization.data(withJSONObject: items), channel: channel)
    }

    private func beta(_ version: String, package: String = "arm64") -> [String: Any] {
        var result = entry(package: package)
        result["tag_name"] = "test-\(version)-bbbbbbb"
        result["assets"] = ["dmg", "xml", "zip"].map { ext in
            ["name": "Cinder-staging-\(version)-bbbbbbb-\(package).\(ext)", "state": "uploaded", "size": 4200] as [String: Any]
        }
        return result
    }

    func testShortTagsKeepTheSelectedReleaseURLAndCommitSpecificPackages() throws {
        for package in ["arm64", "x86_64-experimental"] {
            let bridge = beta("1.1.0-beta0", package: package)
            var next = beta("1.1.0-beta1", package: package)
            next["tag_name"] = "1.1.0-beta1"
            let mixed = [next, bridge]
            guard case .available(let update) = try check(mixed, version: "1.1.0-beta0", package: package)
            else { return XCTFail() }
            XCTAssertEqual(update.version, "1.1.0-beta1")
            XCTAssertEqual(update.filename, "Cinder-staging-1.1.0-beta1-bbbbbbb-\(package).dmg")
            XCTAssertEqual(update.feed.deletingLastPathComponent().lastPathComponent, "1.1.0-beta1")
            XCTAssertTrue(update.matches(archive: update.archive, size: 4200, version: "1.1.0-beta1", build: "101.0.2"))
            XCTAssertEqual(try check(mixed, version: "1.1.0-beta1", package: package), .current)
            XCTAssertEqual(try check(mixed, .stable, package: package), .noRelease)
            next["target_commitish"] = String(repeating: "c", count: 40)
            XCTAssertEqual(try check([next], package: package), .incompatible)
            next["target_commitish"] = "beta"
            XCTAssertEqual(try check([next], package: package), .noRelease)
        }
    }

    func testShortDownloadsTakePriorityAndNeverMixUpdatePackages() throws {
        for (package, arch) in [("arm64", "arm64"), ("x86_64-experimental", "x86_64")] {
            var next = beta("1.1.0-beta1", package: package)
            next["tag_name"] = "1.1.0-beta1"
            let legacy = try XCTUnwrap(next["assets"] as? [[String: Any]])
            let stem = "Cinder-1.1.0-beta1-\(arch)"
            let short = ["dmg", "zip", "xml"].map {
                ["name": "\(stem).\($0)", "state": "uploaded", "size": 123] as [String: Any]
            }
            for assets in [short, legacy + short] {
                next["assets"] = assets
                guard case .available(let update) = try check([next], version: "1.1.0-beta0", package: package)
                else { return XCTFail() }
                XCTAssertEqual(update.filename, stem + ".dmg")
                XCTAssertEqual(update.feed.lastPathComponent, stem + ".xml")
                XCTAssertEqual(update.archive.lastPathComponent, stem + ".zip")
                XCTAssertTrue(update.matches(archive: update.archive, size: 123, version: "1.1.0-beta1", build: "101.0.2"))
            }
            next["assets"] = short
            XCTAssertEqual(try check([next], package: arch == "arm64" ? "x86_64-experimental" : "arm64"), .incompatible)
            for missing in [1, 2] {
                var partial = short
                partial.remove(at: missing)
                next["assets"] = legacy + partial
                guard case .available(let manual) = try check([next], package: package) else { return XCTFail() }
                XCTAssertNil(manual.archiveSize)
            }
        }
    }

    @MainActor func testIntelBeta1WithSavedStablePreferenceFindsNextBeta() async throws {
        let preference = try JSONDecoder().decode(UpdatePreferences.self, from: Data(#"{"channel":"stable"}"#.utf8))
        let arm = ReleaseLookup(version: "1.1.0-beta1", package: "arm64")
        XCTAssertEqual(arm.effectiveChannel(preference.channel), .stable)
        var savedBeta = beta("1.1.0-beta2", package: "x86_64-experimental")
        savedBeta["tag_name"] = "1.1.0-beta2"
        savedBeta["assets"] = ["dmg", "zip", "xml"].map {
            ["name": "Cinder-1.1.0-beta2-x86_64.\($0)", "state": "uploaded", "size": 123] as [String: Any]
        }
        let listing = try JSONSerialization.data(withJSONObject: [entry("1.1.0", sha: nil), savedBeta])
        let revision = try XCTUnwrap(savedBeta["target_commitish"] as? String)
        for package in ["x86_64", "x86_64-experimental"] {
            let intel = ReleaseLookup(version: "1.1.0-beta1", package: package)
            let result = try await intel.checkForApp(intel.effectiveChannel(preference.channel)) { url in
                if url == ReleaseLookup.endpoint { return listing }
                XCTAssertTrue(url.lastPathComponent.hasSuffix("...beta"))
                return try JSONSerialization.data(withJSONObject: [
                    "base_commit": ["sha": revision], "merge_base_commit": ["sha": revision]
                ])
            }
            guard case .available(let update) = result.status else { return XCTFail(package) }
            XCTAssertEqual(update.version, "1.1.0-beta2")
            XCTAssertNil(result.stableVersion)
        }
    }

    func testShortStableDownloadKeepsIntelOnBeta() throws {
        var final = entry("1.1.0", sha: nil)
        final["tag_name"] = "1.1.0"
        final["assets"] = ["arm64", "x86_64"].map {
            ["name": "Cinder-1.1.0-\($0).dmg", "state": "uploaded", "size": 123] as [String: Any]
        }
        guard case .available(let update) = try check([final], .stable, version: "1.1.0-beta1") else { return XCTFail() }
        XCTAssertEqual(update.filename, "Cinder-1.1.0-arm64.dmg")
        XCTAssertEqual(try check([final], .stable, package: "x86_64-experimental"), .incompatible)
    }

    func testStableTagsKeepOriginalDownloadURLsAndExcludePrereleases() throws {
        var final = entry("1.1.0", sha: nil)
        final["assets"] = ["dmg", "xml", "zip"].map { ext in
            ["name": "Cinder-v1.1.0-arm64.\(ext)", "state": "uploaded", "size": 4200] as [String: Any]
        }
        for tag in ["1.1.0", "v1.1.0", "1.1.0-stable"] {
            final["tag_name"] = tag
            guard case .available(let update) = try check([final], .stable, version: "1.1.0-beta1")
            else { return XCTFail(tag) }
            XCTAssertEqual(update.tag, tag)
            XCTAssertEqual(update.version, "1.1.0")
            XCTAssertEqual(update.build, "101.0.99")
            XCTAssertEqual(update.filename, "Cinder-v1.1.0-arm64.dmg")
            for url in [update.download, update.feed, update.archive] {
                XCTAssertEqual(url.deletingLastPathComponent().lastPathComponent, tag)
            }
            XCTAssertTrue(update.matches(archive: update.archive, size: 4200, version: "1.1.0", build: "101.0.99"))
            XCTAssertEqual(try check([final], .stable, version: "1.1.0"), .current)
            XCTAssertEqual(try check([final]), .noRelease)
            var mislabeled = final
            mislabeled["prerelease"] = true
            XCTAssertEqual(try check([mislabeled]), .noRelease)
            XCTAssertEqual(try check([mislabeled], .stable), .noRelease)
        }
        final["tag_name"] = "1.1.0-beta1"
        XCTAssertEqual(try check([final], .stable), .noRelease)
        var preview = beta("1.2.0-beta")
        preview["tag_name"] = "1.2.0-beta"
        guard case .available(let first) = try check([preview]) else { return XCTFail() }
        XCTAssertEqual(first.displayVersion, "1.2.0-beta")
        for tag in ["1.1", "1.1.0.0", "01.1.0", "1.1.0-dev(5.5.1)", "1.1.0-beta0-stable", "1.1.0-beta01",
                    "test-1.1.0-beta1", "1.1.0-beta1-bbbbbbb", "test-1.1.0-beta1-ccccccc",
                    "1.1.0-beta1/other", "1.1.0-stable\n", "v1.1.0-stable"] {
            preview["tag_name"] = tag
            final["tag_name"] = tag
            XCTAssertEqual(try check([preview]), .noRelease, tag)
            XCTAssertEqual(try check([final], .stable), .noRelease, tag)
        }
    }

    func testBetaAndStableBundleOrder() throws {
        let versions = ["1.1.0-beta", "1.1.0-beta0", "1.1.0-beta1", "1.1.0-beta2",
                        "1.1.0-beta10", "1.1.0", "1.1.1-beta", "1.2.0-beta"]
        XCTAssertEqual(versions.compactMap(ReleaseLookup.bundleVersion),
                       ["101.0.0", "101.0.1", "101.0.2", "101.0.3", "101.0.11", "101.0.99", "101.1.0", "102.0.0"])
        for invalid in ["1.1.0-beta.1", "1.1.0-beta01", "1.1.0-beta98", "01.1.0-beta", "1.100.0-beta"] {
            XCTAssertNil(ReleaseLookup.bundleVersion(invalid))
            XCTAssertEqual(try check([beta(invalid)]), .noRelease)
        }
        let candidates = [beta("1.1.0-beta2"), beta("1.1.0-beta10"), entry("1.1.0", build: "999.0.0")]
        guard case .available(let newest) = try check(candidates, version: "1.1.0-beta1") else { return XCTFail() }
        XCTAssertEqual(newest.displayVersion, "1.1.0-beta10")
        for installed in ["1.1.0-beta10", "1.1.0", "1.1.1-beta"] {
            XCTAssertEqual(try check(candidates, version: installed), .current)
        }
        XCTAssertEqual(try check([beta("1.1.0-beta")], .stable), .noRelease)
        guard case .available(let stable) = try check([entry("1.1.0", sha: nil)], .stable,
                                                     version: "1.1.0-beta2") else { return XCTFail() }
        XCTAssertEqual(stable.displayVersion, "1.1.0")
        XCTAssertEqual(stable.build, "101.0.99")
    }

    func testBetaChecksArchitectureAndFeedWithoutDisplayingBundleNumbers() throws {
        for package in ["arm64", "x86_64-experimental"] {
            for installed in ["1.0.0-dev", "1.1.0-dev", "1.1.0-beta"] {
                let listing = [beta("1.1.0-beta0", package: package)]
                guard case .available(let update) = try check(listing, version: installed, package: package)
                else { return XCTFail() }
                XCTAssertEqual(update.displayVersion, "1.1.0-beta0")
                XCTAssertTrue(update.matches(archive: update.archive, size: 4200, version: "1.1.0-beta0", build: "101.0.1"))
                XCTAssertFalse(update.matches(archive: update.archive, size: 4200, version: "1.1.0-beta0", build: "101.0.2"))
            }
        }
        XCTAssertEqual(try check([beta("1.1.0-beta")], package: "x86_64-experimental"), .incompatible)
        var mismatch = beta("1.1.0-beta")
        mismatch["target_commitish"] = "dev"
        XCTAssertEqual(try check([mismatch]), .noRelease)
    }

    func testChannelsExcludeDevAndEachOtherEvenWhenTheOtherVersionIsNewer() throws {
        let stable = entry("1.1.0", sha: nil)
        let dev = entry("9.0.0", build: "999.0.0")
        let preview = beta("1.2.0-beta")
        for installed in ["1.1.0-dev", "1.1.0-beta", "1.1.0-beta0", "1.1.0-beta2"] {
            let mixed = [stable, dev, preview]
            guard case .available(let final) = try check(mixed, .stable, version: installed),
                  case .available(let test) = try check(mixed, .beta, version: installed) else { return XCTFail() }
            XCTAssertEqual(final.displayVersion, "1.1.0")
            XCTAssertEqual(final.filename, "Cinder-v1.1.0-arm64.dmg")
            XCTAssertEqual(test.displayVersion, "1.2.0-beta")
            XCTAssertEqual(try check([dev, stable], version: installed), .noRelease)
            XCTAssertEqual(try check([dev, preview], .stable, version: installed), .noRelease)
        }
        XCTAssertEqual(try check([beta("1.1.0-beta2")], version: "1.1.0"), .current)
        XCTAssertEqual(try check([entry("01.1.0", sha: nil)], .stable), .noRelease)
        XCTAssertEqual(try check([stable, preview], .stable, package: "x86_64-experimental"), .incompatible)
    }

    @MainActor func testStableInvitationKeepsBetaResultSeparate() async throws {
        var stable = entry("1.1.0", sha: nil)
        stable["tag_name"] = "1.1.0"
        let next = beta("1.1.0-beta2")
        let listing = try JSONSerialization.data(withJSONObject: [stable, next])
        let sha = try XCTUnwrap(next["target_commitish"] as? String)
        let comparison = try JSONSerialization.data(withJSONObject: [
            "base_commit": ["sha": sha], "merge_base_commit": ["sha": sha]
        ])
        let lookup = ReleaseLookup(version: "1.1.0-beta1", package: "arm64")
        let result = try await lookup.checkForApp(.beta) { url in
            if url == ReleaseLookup.endpoint { return listing }
            XCTAssertTrue(["1.1.0...main", "test-1.1.0-beta2-bbbbbbb...beta"].contains(url.lastPathComponent))
            return comparison
        }
        guard case .available(let update) = result.status else { return XCTFail() }
        XCTAssertEqual(update.version, "1.1.0-beta2")
        XCTAssertEqual(result.stableVersion, "1.1.0")
        let unverified = try await lookup.checkForApp(.beta) { url in
            if url == ReleaseLookup.endpoint { return listing }
            if url.lastPathComponent.hasSuffix("...main") { throw URLError(.timedOut) }
            return comparison
        }
        XCTAssertEqual(unverified.status, result.status)
        XCTAssertNil(unverified.stableVersion)

        let failedBeta = try await lookup.checkForApp(.beta) { url in
            if url == ReleaseLookup.endpoint { return listing }
            if url.lastPathComponent.hasSuffix("...beta") { throw URLError(.timedOut) }
            return comparison
        }
        XCTAssertNil(failedBeta.status)
        XCTAssertEqual(failedBeta.stableVersion, "1.1.0")
        do {
            _ = try await lookup.checkForApp(.beta) { url in
                if url == ReleaseLookup.endpoint { return listing }
                throw URLError(.timedOut)
            }
            XCTFail("Neither channel could be verified")
        } catch {
            XCTAssertEqual((error as NSError).domain, NSURLErrorDomain)
            XCTAssertEqual((error as NSError).code, NSURLErrorTimedOut)
        }
    }

    @MainActor func testInvitationRequiresPublishedCompatibleStableOnMainAndLaunchSeries() async throws {
        var stable = entry("1.1.0", sha: nil)
        stable["tag_name"] = "1.1.0"
        let lookup = ReleaseLookup(version: "1.1.0-beta0", package: "arm64")
        let intel = entry("1.1.0", sha: nil, package: "x86_64")
        for override in [["draft": true], ["prerelease": true], ["published_at": NSNull()],
                         ["assets": []], intel, ["tag_name": "1.0.9"]] as [[String: Any]] {
            let data = try JSONSerialization.data(withJSONObject: [stable.merging(override) { _, new in new }])
            let result = try await lookup.checkForApp(.beta) { url in
                XCTAssertEqual(url, ReleaseLookup.endpoint)
                return data
            }
            XCTAssertNil(result.stableVersion)
        }
        let listing = try JSONSerialization.data(withJSONObject: [stable])
        for (installed, arch) in [("1.1.0-beta1", "x86_64-experimental"), ("1.1.0-beta", "x86_64"),
                                  ("1.1.0", "arm64"), ("2.0.0-beta", "arm64")] {
            let client = ReleaseLookup(version: installed, package: arch)
            let result = try await client.checkForApp(.beta) { url in
                XCTAssertEqual(url, ReleaseLookup.endpoint)
                return listing
            }
            XCTAssertNil(result.stableVersion)
        }
        let sha = String(repeating: "a", count: 40)
        let other = String(repeating: "b", count: 40)
        for channel in [UpdateChannel.beta, .stable] {
            let result = try await lookup.checkForApp(channel) { url in
                if url == ReleaseLookup.endpoint { return listing }
                XCTAssertEqual(url.lastPathComponent, "1.1.0...main")
                return try JSONSerialization.data(withJSONObject: [
                    "base_commit": ["sha": sha], "merge_base_commit": ["sha": channel == .beta ? other : sha]
                ])
            }
            XCTAssertNil(result.stableVersion)
            if channel == .stable {
                guard case .available(let update) = result.status else { return XCTFail() }
                XCTAssertEqual(update.version, "1.1.0")
            }
        }
    }

    @MainActor func testLaunchBetasCanJoinStableAfterAPatchButNotAcrossMajorVersions() async throws {
        let lookup = ReleaseLookup(version: "1.1.0-beta1", package: "arm64")
        let sha = String(repeating: "a", count: 40)
        for version in ["1.1.0", "1.1.1", "2.0.0"] {
            let listing = try JSONSerialization.data(withJSONObject: [entry(version, sha: nil)])
            let result = try await lookup.checkForApp(.beta) { url in
                if url == ReleaseLookup.endpoint { return listing }
                XCTAssertEqual(url.lastPathComponent, "v\(version)...main")
                return try JSONSerialization.data(withJSONObject: [
                    "base_commit": ["sha": sha], "merge_base_commit": ["sha": sha]
                ])
            }
            XCTAssertEqual(result.status, .noRelease)
            XCTAssertEqual(result.stableVersion, version == "2.0.0" ? nil : version)
        }
    }

    @MainActor func testBranchMembershipAndExactBetaRevision() async throws {
        let lookup = ReleaseLookup(version: "1.1.0-beta", package: "arm64")
        var stable = entry("1.1.0", sha: nil)
        stable["tag_name"] = "1.1.0"
        var next = beta("1.2.0-beta")
        next["tag_name"] = "1.2.0-beta"
        let listing = try JSONSerialization.data(withJSONObject: [stable, next, beta("1.1.0-beta0")])
        let sha = try XCTUnwrap(next["target_commitish"] as? String)
        @Sendable func comparison(_ base: String, _ mergeBase: String) throws -> Data {
            try JSONSerialization.data(withJSONObject: ["base_commit": ["sha": base], "merge_base_commit": ["sha": mergeBase]])
        }
        let final = try await lookup.check(.stable) { url in
            if url == ReleaseLookup.endpoint { return listing }
            XCTAssertEqual(url.lastPathComponent, "1.1.0...main")
            return try comparison(sha, sha)
        }
        guard case .available(let release) = final else { return XCTFail() }
        XCTAssertEqual(release.version, "1.1.0")
        for wrongCommit in [false, true] {
            let result = try await lookup.check(.beta) { url in
                if url == ReleaseLookup.endpoint { return listing }
                XCTAssertTrue(url.lastPathComponent.hasSuffix("...beta"))
                if url.lastPathComponent.contains("1.2.0") {
                    let different = String(repeating: "d", count: 40)
                    return try comparison(wrongCommit ? different : sha, different)
                }
                return try comparison(sha, sha)
            }
            guard case .available(let update) = result else { return XCTFail() }
            XCTAssertEqual(update.version, "1.1.0-beta0")
        }
        let onlyBeta = try JSONSerialization.data(withJSONObject: [next])
        let empty = try await lookup.check(.stable) { url in
            XCTAssertEqual(url, ReleaseLookup.endpoint)
            return onlyBeta
        }
        XCTAssertEqual(empty, .noRelease)
        do {
            _ = try await lookup.check(.beta) { url in
                if url == ReleaseLookup.endpoint { return listing }
                throw URLError(.notConnectedToInternet)
            }
            XCTFail("An unverified tag must not be offered")
        } catch {
            let failure = error as NSError
            XCTAssertEqual(failure.domain, NSURLErrorDomain)
            XCTAssertEqual(failure.code, URLError.Code.notConnectedToInternet.rawValue)
        }
    }

    func testOnlyMatchingUploadedFeedAndArchiveOfferInstallation() throws {
        for package in ["arm64", "x86_64-experimental"] {
            var listing = beta("1.1.0-beta", package: package)
            let stem = "Cinder-staging-1.1.0-beta-bbbbbbb-\(package)"
            let assets = Array(try XCTUnwrap(listing["assets"] as? [[String: Any]]).prefix(1))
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
            XCTAssertTrue(update.matches(archive: update.archive, size: 4200, version: "1.1.0-beta", build: "101.0.0"))
            XCTAssertFalse(update.matches(archive: update.download, size: 4200, version: "1.1.0-beta", build: "101.0.0"))
            XCTAssertFalse(update.matches(archive: update.archive, size: 4200, version: "1.1.0-beta", build: "101.0.1"))
            XCTAssertFalse(update.matches(archive: update.archive, size: 1, version: "1.1.0-beta", build: "101.0.0"))
        }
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
        var bad = beta("1.1.0-beta")
        bad["tag_name"] = "test-1.1.0-beta-bbbbbbb/other"
        var mismatch = beta("1.1.0-beta")
        mismatch["target_commitish"] = "dev"
        var unpublished = beta("1.1.0-beta")
        unpublished["published_at"] = NSNull()
        XCTAssertEqual(try check([bad, mismatch, unpublished]), .noRelease)
        XCTAssertEqual(try check([beta("1.1.0-beta", package: "x86_64-experimental")]), .incompatible)
        XCTAssertEqual(try check([beta("1.1.0-beta")], package: "x86_64-experimental"), .incompatible)
        XCTAssertThrowsError(try ReleaseLookup().status(Data("{}".utf8), channel: .beta))
    }
}
