import SwiftUI
import CinderCore

@MainActor final class UpdateCheck: ObservableObject {
    enum State: Equatable {
        case idle, checking, result(ReleaseStatus), failed
    }

    @Published private(set) var state: State = .idle
    private var task: Task<Void, Never>?
    private let lookup: @Sendable (UpdateChannel) async throws -> ReleaseStatus

    init(lookup: @escaping @Sendable (UpdateChannel) async throws -> ReleaseStatus = {
        try await ReleaseLookup().check($0)
    }) {
        self.lookup = lookup
    }

    func reset() {
        task?.cancel()
        task = nil
        state = .idle
    }

    @discardableResult
    func check(_ channel: UpdateChannel) -> Task<Void, Never> {
        task?.cancel()
        state = .checking
        let request = Task { [weak self, lookup] in
            let next: State
            do { next = .result(try await lookup(channel)) }
            catch { next = .failed }
            guard !Task.isCancelled else { return }
            self?.state = next
        }
        task = request
        return request
    }
}
