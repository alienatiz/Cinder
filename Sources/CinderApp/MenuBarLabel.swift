import SwiftUI
import Combine
import CinderCore

extension AppModel {
    func menuBarStatus(elapsed: Int) -> (symbol: String, label: String) {
        if musicTransport.active { return (playbackSymbol, playbackStatus) }
        if checkingOutput { return ("speaker.wave.2", playbackStatus) }
        if planRun?.nextStart != nil { return ("moon", playbackStatus) }
        if armed != nil { return ("clock", playbackStatus) }
        switch state {
        case .idle: return ("flame", playbackStatus)
        case .preparing: return ("hourglass", playbackStatus)
        case .stopping: return ("stop", playbackStatus)
        case .paused, .pausing: return ("pause", playbackStatus)
        case .completed where planRun?.phase == .cancelled: return ("flame", playbackStatus)
        case .playing where settings.selectedProgram == .fullCycle:
            let step = Cycle.step(at: Double(elapsed))
            if step == 1 || step == 5 { return ("moon", t("Rest")) }
            return (playbackSymbol, playbackStatus)
        default: return (playbackSymbol, playbackStatus)
        }
    }
}

extension MenuBarDisplay {
    var showsText: Bool { self != .icon && self != .ring }

    var label: String {
        switch self {
        case .icon: "Icon only"
        case .ring: "Progress ring"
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
        guard !model.checkingOutput, model.menuBarDisplay.showsText else { return nil }
        if let next = model.planRun?.nextStart {
            title = model.t("Next session")
            value = Cycle.time(ceil(max(0, next.timeIntervalSince(now))))
        } else if let start = model.armed {
            title = model.t("Next scheduled start")
            value = start.formatted(date: .omitted, time: .shortened)
        } else {
            guard [.playing, .pausing, .paused].contains(model.state) else { return nil }
            title = model.t(model.menuBarDisplay.label)
            let duration = max(1, Int(ceil(model.sessionDurationSeconds)))
            let position = min(duration, max(0, elapsed))
            switch model.menuBarDisplay {
            case .icon, .ring: return nil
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
            if model.menuBarDisplay.showsText, model.planRun?.nextStart != nil {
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
        let status = model.menuBarStatus(elapsed: elapsed)
        let reading = MenuBarReading(model: model, elapsed: elapsed, now: now)
        let ring = MenuBarRing(model: model, elapsed: elapsed)
        let value = ring.map { model.t("Session progress") + " " + String($0.percent) + "%" }
            ?? reading.map { $0.title + " " + $0.value }
        let detail = status.label + (value.map { ", " + $0 } ?? "")
        return HStack(spacing: 4) {
            Image(nsImage: MenuBarIcon.image(symbol: status.symbol, ring: ring))
                .renderingMode(.original)
            if let reading { Text(verbatim: reading.value).monospacedDigit() }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cinder")
        .accessibilityValue(Text(detail))
        .help(detail)
    }
}

struct ScheduleCountdown<Content: View>: View {
    @ObservedObject var display: ScheduleDisplay
    @ViewBuilder var content: (Date) -> Content

    var body: some View { content(display.now) }
}
