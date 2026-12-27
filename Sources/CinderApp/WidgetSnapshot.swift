import Foundation

/// The extension reads only this small, replaceable snapshot. No session records or paths.
struct WidgetSnapshot: Codable, Equatable, Sendable {
    struct Profile: Codable, Equatable, Sendable, Identifiable {
        let id: UUID
        let name: String
        let signalSeconds: Double
        let targetSeconds: Double

        var progress: Double { min(1, max(0, signalSeconds / max(1, targetSeconds))) }
    }

    static let profileKind = "CinderEarphones"
    static let sessionKind = "CinderSession"
    enum Phase: String, Codable, Sendable {
        case idle, preparing, playing, paused, scheduled, resting, completed, failed, stale
    }

    let date: Date
    var phase: Phase
    let language: String
    var duration: Double = 0
    var elapsed: Double = 0
    var start: Date?
    var finish: Date?
    var earphone: String?
    var output: String?
    var signal: String?
    var profiles: [Profile]?

    static var sharedURL: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "CinderWidgetGroup") as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("cinder-widget-v1.json")
    }

    func save(to url: URL) throws {
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }

    static func load(from url: URL?) -> Self? {
        guard let url, let data = try? Data(contentsOf: url), data.count <= 131072 else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    var deadline: Date? {
        switch phase {
        case .playing: date.addingTimeInterval(max(0, duration - elapsed))
        case .scheduled, .resting: start
        default: nil
        }
    }

    // The timeline can outlive the host. Never infer that playback finished or restarted.
    var expires: Date? {
        switch phase {
        case .playing: min(deadline ?? date, date.addingTimeInterval(45 * 60))
        case .preparing: date.addingTimeInterval(5 * 60)
        case .scheduled, .resting: start
        default: nil
        }
    }

    func visible(at now: Date) -> Self {
        guard let expires, now >= expires else { return self }
        var copy = self
        copy.phase = .stale
        copy.finish = nil
        return copy
    }
}
