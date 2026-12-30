import SwiftUI
import CinderCore
import CinderPlatform

@MainActor final class UpdateCheck: ObservableObject {
    enum Source: Sendable {
        case launch, settings, terminal
    }
    enum State: Equatable {
        case idle, checking, result(ReleaseStatus), failed
    }
    enum Transfer: Equatable {
        case idle, downloading, saved(URL), failed, invalid, cannotSave
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var transfer: Transfer = .idle
    @Published var showingLaunchOffer = false
    @Published var showingStableOffer = false
    @Published private(set) var stableVersion: String?
    var terminalSelection: TerminalUpdate.Selection?
    private var checkedAtLaunch = false
    private var task: Task<Void, Never>?
    private let lookup: @Sendable (UpdateChannel, Source) async throws -> AppUpdateResult

    init(lookup: @escaping @Sendable (UpdateChannel, Source) async throws -> AppUpdateResult = { channel, source in
        let client = ReleaseLookup()
        if source == .terminal { return AppUpdateResult(status: try await client.check(channel)) }
        return try await client.checkForApp(channel)
    }) {
        self.lookup = lookup
    }

    convenience init(lookup: @escaping @Sendable (UpdateChannel) async throws -> ReleaseStatus) {
        self.init { channel, _ in AppUpdateResult(status: try await lookup(channel)) }
    }

    @discardableResult
    func checkAtLaunch(_ channel: UpdateChannel) -> Task<Void, Never>? {
        guard !checkedAtLaunch else { return nil }
        checkedAtLaunch = true
        guard case .idle = state else { return nil }
        return check(channel, source: .launch)
    }

    var available: ReleaseUpdate? {
        if case .result(.available(let update)) = state { return update }
        return nil
    }

    private func clearOffers() {
        terminalSelection = nil
        showingLaunchOffer = false
        showingStableOffer = false
        stableVersion = nil
        task?.cancel()
        task = nil
    }

    func reset() {
        clearOffers()
        state = .idle
        transfer = .idle
    }

    @discardableResult
    func check(_ channel: UpdateChannel, source: Source = .terminal) -> Task<Void, Never> {
        clearOffers()
        state = .checking
        transfer = .idle
        let request = Task { [weak self, lookup] in
            do {
                let result = try await lookup(channel, source)
                guard let self, !Task.isCancelled else { return }
                state = result.status.map(State.result) ?? .failed
                guard terminalSelection == nil, source != .terminal else { return }
                if channel == .beta, let version = result.stableVersion {
                    stableVersion = version
                    showingStableOffer = source == .launch
                } else if source == .launch, available != nil {
                    showingLaunchOffer = true
                }
            } catch {
                if !Task.isCancelled { self?.state = .failed }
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
