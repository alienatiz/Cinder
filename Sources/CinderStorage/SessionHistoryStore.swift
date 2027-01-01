import CryptoKit
import Foundation
import CinderCore

public struct SessionHistoryStore: Sendable {
    private static let sizeLimit = 4_000_000
    public let file: URL
    public init(directory: URL) { file = directory.appendingPathComponent("swift-history-v1.json") }
    fileprivate func read() throws -> Data? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        guard (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max) <= Self.sizeLimit else {
            throw CinderError.audio("Session history exceeds 4 MB.")
        }
        return try Data(contentsOf: file)
    }
    public func load() throws -> SessionHistory {
        guard let data = try read() else { return SessionHistory() }
        let result = try JSONDecoder().decode(SessionHistory.self, from: data)
        try result.validate(); return result
    }
    fileprivate func encoded(_ history: SessionHistory) throws -> Data {
        try history.validate()
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(history)
        guard data.count <= Self.sizeLimit else { throw CinderError.audio("Session history exceeds 4 MB.") }
        return data
    }
    public func save(_ history: SessionHistory) throws {
        let data = try encoded(history)
        try PendingGainEdit.requireClear(in: file.deletingLastPathComponent())
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
    }
}

// The history replacement commits the pair. Until then the previous presets
// must be recoverable even if the process exits without running a catch block.
struct PendingGainEdit: Codable {
    let original: GainPresetLibrary
    let updated: GainPresetLibrary
    let historyDigest: Data

    static func file(in directory: URL) -> URL {
        directory.appendingPathComponent("pending-gain-edit.json")
    }

    static func requireClear(in directory: URL) throws {
        guard !FileManager.default.fileExists(atPath: file(in: directory).path) else {
            throw CinderError.audio("Gain presets changed on disk.")
        }
    }

    func stage(in directory: URL) throws {
        try Self.requireClear(in: directory)
        try updated.validate()
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.sizeLimit else { throw CinderError.audio("Gain preset library exceeds 512 KB.") }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: Self.file(in: directory), options: .atomic)
    }

    static let sizeLimit = 1_100_000
}

/// FIFO writes and an explicit shutdown flush; no disk work runs in audio callbacks.
public final class SessionHistoryWriter: Sendable {
    private let store: SessionHistoryStore
    private let queue = DispatchQueue(label: "local.chu.cinder.history", qos: .utility)
    public init(directory: URL) { store = SessionHistoryStore(directory: directory) }
    public func save(_ history: SessionHistory, completion: @escaping @Sendable (Bool) -> Void) {
        queue.async { [store] in
            do { try store.save(history); completion(true) }
            catch { completion(false) }
        }
    }
    public func saveAndWait(_ history: SessionHistory) throws {
        try queue.sync { try store.save(history) }
    }

    /// Called by the exclusive session owner before the GUI or CLI reads either file.
    public static func recoverGainEdit(in directory: URL) throws {
        let marker = PendingGainEdit.file(in: directory)
        guard FileManager.default.fileExists(atPath: marker.path) else { return }
        guard (try marker.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max) <= PendingGainEdit.sizeLimit else {
            throw CinderError.audio("Gain presets changed on disk.")
        }
        let edit = try JSONDecoder().decode(PendingGainEdit.self, from: Data(contentsOf: marker))
        guard edit.historyDigest.count == SHA256.Digest.byteCount else {
            throw CinderError.audio("Gain presets changed on disk.")
        }
        let presets = GainPresetStore(directory: directory)
        if try presets.load() == edit.updated {
            let history = try SessionHistoryStore(directory: directory).read()
            let digest = history.map { Data(SHA256.hash(data: $0)) }
            if digest != edit.historyDigest { try presets.replace(edit.original) }
        }
        try FileManager.default.removeItem(at: marker)
    }
    /// A profile edit must follow queued history writes and finish before the editor closes.
    public func save(_ history: SessionHistory, replacing library: GainPresetLibrary,
                     with updated: GainPresetLibrary) throws {
        try queue.sync {
            let directory = store.file.deletingLastPathComponent()
            let presets = GainPresetStore(directory: directory)
            guard try presets.load() == library else { throw CinderError.audio("Gain presets changed on disk.") }
            let data = try store.encoded(history)
            let marker = PendingGainEdit.file(in: directory)
            let edit = PendingGainEdit(original: library, updated: updated, historyDigest: Data(SHA256.hash(data: data)))
            try edit.stage(in: directory)
            do { try presets.replace(updated) }
            catch {
                try FileManager.default.removeItem(at: marker)
                throw error
            }
            do { try data.write(to: store.file, options: .atomic) }
            catch {
                try presets.replace(library)
                try FileManager.default.removeItem(at: marker)
                throw error
            }
            // Both files are committed. A failed cleanup can be retried on the next launch.
            try? FileManager.default.removeItem(at: marker)
        }
    }
    public func flush() { queue.sync {} }
}
