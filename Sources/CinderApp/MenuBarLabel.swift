import SwiftUI
import Combine
import CinderCore

struct MenuBarReading: Equatable {
    let title: String
    let value: String

    @MainActor init?(model: AppModel, elapsed: Int, now: Date) {
        guard !model.checkingOutput else { return nil }
        if let next = model.planRun?.nextStart {
            title = model.t("Next session")
            value = Cycle.time(ceil(max(0, next.timeIntervalSince(now))))
        } else if let start = model.armed {
            title = model.t("Next scheduled start")
            value = start.formatted(date: .omitted, time: .shortened)
        } else {
            guard [.playing, .pausing, .paused].contains(model.state) else { return nil }
            title = model.t("Remaining session time")
            value = Cycle.time(max(0, model.sessionDurationSeconds - Double(elapsed)))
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
            if model.planRun?.nextStart != nil {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    label(at: context.date)
                }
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
