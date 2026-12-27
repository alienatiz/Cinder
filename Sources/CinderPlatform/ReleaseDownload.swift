import CinderCore
import CoreServices
import CryptoKit
import Foundation

public enum ReleaseDownload {
    public enum Failure: Error { case verification, save }

    public static func fetch(_ update: ReleaseUpdate, directory: URL) async throws -> URL {
        guard let digest = update.digest, digest.hasPrefix("sha256:"), digest.count == 71,
              (1...512 * 1024 * 1024).contains(update.size) else { throw Failure.verification }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let (temporary, response) = try await session.download(from: update.download)
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let url = http.url, url.scheme == "https",
              ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"].contains(url.host)
        else { throw URLError(.badServerResponse) }
        return try save(temporary, update: update, directory: directory)
    }

    static func save(_ file: URL, update: ReleaseUpdate, directory: URL) throws -> URL {
        let stream = try FileHandle(forReadingFrom: file)
        defer { try? stream.close() }
        var hash = SHA256()
        var count: Int64 = 0
        while let block = try stream.read(upToCount: 1024 * 1024), !block.isEmpty {
            try Task.checkCancellation()
            count += Int64(block.count)
            guard count <= update.size else { throw Failure.verification }
            hash.update(data: block)
        }
        let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard count == update.size, update.digest == "sha256:" + digest else { throw Failure.verification }
        // Keep the normal macOS first-open checks for internet downloads.
        let quarantine: [String: Any] = [
            kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String,
            kLSQuarantineDataURLKey as String: update.download,
            kLSQuarantineOriginURLKey as String: update.page,
            kLSQuarantineAgentNameKey as String: Identity.name
        ]
        do {
            try (file as NSURL).setResourceValue(quarantine, forKey: .quarantinePropertiesKey)
            let target = directory.appendingPathComponent(update.filename)
            for index in 0...99 {
                let path = index == 0 ? target : directory.appendingPathComponent(
                    "\(target.deletingPathExtension().lastPathComponent) (\(index)).dmg")
                try Task.checkCancellation()
                do {
                    try FileManager.default.moveItem(at: file, to: path)
                    return path
                } catch CocoaError.fileWriteFileExists { continue }
            }
        } catch is CancellationError { throw CancellationError() }
        catch { throw Failure.save }
        throw Failure.save
    }
}
