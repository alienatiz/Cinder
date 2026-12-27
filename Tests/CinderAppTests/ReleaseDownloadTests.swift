import XCTest
import CryptoKit
@testable import CinderCore
@testable import CinderPlatform
@testable import CinderApp

final class ReleaseDownloadTests: XCTestCase {
    private let content = Data(repeating: 42, count: 1_100_000)
    private func update(_ digest: String?) -> ReleaseUpdate {
        ReleaseUpdate(version: "1.0.0-dev", published: .now, tag: "test-1.0.0-dev-abcdef0",
                      filename: "Cinder-test-arm64.dmg", size: Int64(content.count), digest: digest)
    }

    func testVerifiedDownloadPreservesExistingFilesAndQuarantine() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let temporary = folder.appendingPathComponent("transfer")
        try content.write(to: temporary)
        let release = update("sha256:" + SHA256.hash(data: content).map { String(format: "%02x", $0) }.joined())
        let existing = folder.appendingPathComponent(release.filename)
        try Data([1]).write(to: existing)
        let saved = try ReleaseDownload.save(temporary, update: release, directory: folder)
        XCTAssertEqual(saved.lastPathComponent, "Cinder-test-arm64 (1).dmg")
        XCTAssertEqual(try Data(contentsOf: existing), Data([1]))
        XCTAssertEqual(try Data(contentsOf: saved), content)
        XCTAssertNotNil(try saved.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties)
    }

    func testDownloadRejectsMissingDigestTamperingAndTruncation() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let temporary = folder.appendingPathComponent("transfer")
        let bad = "sha256:" + String(repeating: "0", count: 64)
        for (data, digest) in [(content, nil), (content, bad), (Data([1]), bad)] {
            try data.write(to: temporary)
            let release = update(digest)
            XCTAssertThrowsError(try ReleaseDownload.save(temporary, update: release, directory: folder)) {
                XCTAssertEqual($0 as? ReleaseDownload.Failure, .verification)
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent(release.filename).path))
        }
    }
}
