import Foundation
import CinderCore

public struct SessionHistoryStore: Sendable {
    public let file: URL
    public init(directory: URL) { file = directory.appendingPathComponent("swift-history-v1.json") }
    public func load() throws -> SessionHistory {
        guard FileManager.default.fileExists(atPath: file.path) else { return SessionHistory() }
        guard (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max) <= 4_000_000 else {
            throw CinderError.audio("Session history exceeds 4 MB.")
        }
        let result = try JSONDecoder().decode(SessionHistory.self, from: Data(contentsOf: file))
        try result.validate(); return result
    }
    public func save(_ history: SessionHistory) throws {
        try history.validate()
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(history)
        guard data.count <= 4_000_000 else { throw CinderError.audio("Session history exceeds 4 MB.") }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
    }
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
    /// A profile edit must follow queued history writes and finish before the editor closes.
    public func save(_ history: SessionHistory, replacing library: GainPresetLibrary,
                     with updated: GainPresetLibrary) throws {
        try queue.sync {
            let presets = GainPresetStore(directory: store.file.deletingLastPathComponent())
            guard try presets.load() == library else { throw CinderError.audio("Gain presets changed on disk.") }
            try presets.save(updated)
            do { try store.save(history) }
            catch {
                try presets.save(library)
                throw error
            }
        }
    }
    public func flush() { queue.sync {} }
}
