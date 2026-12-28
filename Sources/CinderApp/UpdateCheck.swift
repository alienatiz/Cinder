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
    @Published var showingLaunchOffer = false
    var terminalSelection: TerminalUpdate.Selection?
    private var checkedAtLaunch = false
    private var task: Task<Void, Never>?
    private let lookup: @Sendable (UpdateChannel) async throws -> ReleaseStatus

    init(lookup: @escaping @Sendable (UpdateChannel) async throws -> ReleaseStatus = {
        try await ReleaseLookup().check($0)
    }) {
        self.lookup = lookup
    }

    @discardableResult
    func checkAtLaunch(_ channel: UpdateChannel) -> Task<Void, Never>? {
        guard !checkedAtLaunch else { return nil }
        checkedAtLaunch = true
        guard case .idle = state else { return nil }
        return check(channel, atLaunch: true)
    }

    var available: ReleaseUpdate? {
        if case .result(.available(let update)) = state { return update }
        return nil
    }

    func reset() {
        terminalSelection = nil
        showingLaunchOffer = false
        task?.cancel()
        task = nil
        state = .idle
        transfer = .idle
    }

    @discardableResult
    func check(_ channel: UpdateChannel, atLaunch: Bool = false) -> Task<Void, Never> {
        terminalSelection = nil
        showingLaunchOffer = false
        task?.cancel()
        state = .checking
        transfer = .idle
        let request = Task { [weak self, lookup] in
            let next: State
            do { next = .result(try await lookup(channel)) }
            catch { next = .failed }
            guard !Task.isCancelled else { return }
            self?.state = next
            if atLaunch, self?.terminalSelection == nil, case .result(.available) = next {
                self?.showingLaunchOffer = true
            }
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
