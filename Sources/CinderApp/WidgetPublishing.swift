import Foundation
import WidgetKit
import CinderCore
import OSLog

extension AppModel {
    func widgetSnapshot(at now: Date, quitting: Bool = false) -> WidgetSnapshot {
        let phase: WidgetSnapshot.Phase
        if quitting || checkingOutput { phase = .idle }
        else if planRun?.nextStart != nil { phase = .resting }
        else if armed != nil { phase = .scheduled }
        else {
            switch state {
            case .playing: phase = .playing
            case .paused, .pausing: phase = .paused
            case .preparing: phase = .preparing
            case .completed where planRun?.phase != .cancelled: phase = .completed
            case .failed: phase = .failed
            default: phase = .idle
            }
        }
        var value = WidgetSnapshot(date: now, phase: phase, language: language)
        let library = earphones
        var profiles = library.profiles
        if let index = profiles.firstIndex(where: { $0.id == library.selectedID }), index != 0 {
            let selected = profiles.remove(at: index)
            profiles.insert(selected, at: 0)
        }
        value.profiles = profiles.map {
            WidgetSnapshot.Profile(id: $0.id, name: $0.name, signalSeconds: $0.signalSeconds, targetSeconds: $0.targetSeconds)
        }
        guard phase != .idle else { return value }
        value.start = planRun?.nextStart ?? armed
        value.duration = sessionDurationSeconds
        value.elapsed = min(value.duration, max(0, snapshot.elapsed))
        value.finish = estimatedPlanEnd(at: now)
        value.earphone = activeEarphone?.name
        value.output = device?.name
        value.signal = t(settings.selectedProgram.label)
        return value
    }
}

/// Coalesce related changes after the current main-actor turn. The render callback never touches WidgetKit.
@MainActor final class WidgetPublisher {
    private let url: URL
    private let reload: () -> Void
    private var task: Task<Void, Never>?
    private var lastWrite = Date.distantPast
    private var lastRefresh = Date.distantPast
    private var closed = false

    init?(url: URL? = WidgetSnapshot.sharedURL, reload: @escaping () -> Void = {
        WidgetCenter.shared.reloadAllTimelines()
    }) {
        guard let url else { return nil }
        self.url = url
        self.reload = reload
    }

    func changed(_ model: AppModel) {
        guard task == nil, !closed else { return }
        task = Task { [weak self, weak model] in
            guard let self, let model, !Task.isCancelled else { return }
            self.task = nil
            self.write(model.widgetSnapshot(at: .now), refresh: true)
        }
    }

    func checkpoint(_ model: AppModel, now: Date) {
        guard !closed, model.state == .playing, now.timeIntervalSince(lastWrite) >= 300 else { return }
        write(model.widgetSnapshot(at: now), refresh: now.timeIntervalSince(lastRefresh) >= 1800)
    }

    func shutdown(_ model: AppModel) {
        closed = true
        task?.cancel()
        write(model.widgetSnapshot(at: .now, quitting: true), refresh: true)
    }

    private func write(_ snapshot: WidgetSnapshot, refresh: Bool) {
        do {
            try snapshot.save(to: url)
            lastWrite = snapshot.date
            if refresh { lastRefresh = snapshot.date; reload() }
        } catch {
            Logger(subsystem: Identity.bundleID, category: "Widgets").error("Could not save widget status.")
        }
    }
}
