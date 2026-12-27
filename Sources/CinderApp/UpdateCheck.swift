import SwiftUI
import CinderCore
import CinderPlatform

@MainActor final class UpdateCheck: ObservableObject {
    enum State: Equatable {
        case idle, checking, result(ReleaseStatus), failed
    }
    enum Transfer: Equatable {
        case idle, downloading, saved(URL), failed, invalid, cannotSave
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var transfer: Transfer = .idle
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
        transfer = .idle
    }

    @discardableResult
    func check(_ channel: UpdateChannel) -> Task<Void, Never> {
        task?.cancel()
        state = .checking
        transfer = .idle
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

    func cancelDownload() {
        guard transfer == .downloading else { return }
        task?.cancel()
        transfer = .idle
    }

    func download() {
        guard case .result(.available(let update)) = state, transfer != .downloading else { return }
        transfer = .downloading
        task = Task { [weak self] in
            let result: Transfer
            do {
                let folder = try FileManager.default.url(for: .downloadsDirectory, in: .userDomainMask,
                                                         appropriateFor: nil, create: true)
                result = .saved(try await ReleaseDownload.fetch(update, directory: folder))
            } catch ReleaseDownload.Failure.verification { result = .invalid }
            catch ReleaseDownload.Failure.save { result = .cannotSave }
            catch { result = .failed }
            guard !Task.isCancelled else { return }
            self?.transfer = result
        }
    }
}
