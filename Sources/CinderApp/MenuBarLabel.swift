import SwiftUI
import Combine
import CinderCore

extension MenuBarDisplay {
    var label: String {
        switch self {
        case .icon: "Icon only"
        case .elapsed: "Elapsed time"
        case .remaining: "Remaining session time"
        case .progress: "Session progress"
        case .finish: "Plan finish time"
        }
    }
}

struct MenuBarReading: Equatable {
    let title: String
    let value: String

    @MainActor init?(model: AppModel, elapsed: Int, now: Date) {
        guard !model.checkingOutput, model.menuBarDisplay != .icon else { return nil }
        if let next = model.planRun?.nextStart {
            title = model.t("Next session")
            value = Cycle.time(ceil(max(0, next.timeIntervalSince(now))))
        } else if let start = model.armed {
            title = model.t("Next scheduled start")
            value = start.formatted(date: .omitted, time: .shortened)
        } else {
            guard [.playing, .pausing, .paused].contains(model.state) else { return nil }
            title = model.t(model.menuBarDisplay.label)
            let duration = max(1, Int(model.sessionDurationSeconds))
            let position = min(duration, max(0, elapsed))
            switch model.menuBarDisplay {
            case .icon: return nil
            case .elapsed: value = Cycle.time(Double(position))
            case .remaining: value = Cycle.time(Double(duration - position))
            case .progress: value = "\(position * 100 / duration)%"
            case .finish:
                guard let end = model.estimatedPlanEnd(at: now) else { return nil }
                value = end.formatted(date: .omitted, time: .shortened)
            }
        }
    }
}

@MainActor struct MenuBarLabel: View {
    @ObservedObject var model: AppModel
    @State private var elapsed: Int

    init(model: AppModel) {
        self.model = model
        _elapsed = State(initialValue: Int(model.snapshot.elapsed))
    }

    var body: some View {
        Group {
            if model.menuBarDisplay != .icon, model.planRun?.nextStart != nil {
                ScheduleCountdown(display: model.scheduleDisplay) { now in label(at: now) }
            } else {
                label(at: .now)
            }
        }
        // Follow the engine even with the window closed, without redrawing on meter updates.
        .onReceive(model.playbackDisplay.$snapshot.map { Int($0.elapsed) }.removeDuplicates()) {
            elapsed = $0
        }
    }

    private func label(at now: Date) -> some View {
        let reading = MenuBarReading(model: model, elapsed: elapsed, now: now)
        let detail = reading.map { $0.title + " " + $0.value } ?? model.t("Cinder status and controls")
        return HStack(spacing: 4) {
            Image(systemName: "flame.fill")
            if let reading { Text(verbatim: reading.value).monospacedDigit() }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cinder")
        .accessibilityValue(Text(model.playbackStatus + " · " + detail))
        .help(detail)
    }
}

struct ScheduleCountdown<Content: View>: View {
    @ObservedObject var display: ScheduleDisplay
    @ViewBuilder var content: (Date) -> Content

    var body: some View { content(display.now) }
}
