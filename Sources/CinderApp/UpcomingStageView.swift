import SwiftUI
import CinderCore

extension AppModel {
    func stageName(_ index: Int) -> String {
        guard index == 3 else { return t(Cycle.names[index]) }
        let hasMusic = settings.selectedMusicSource == .preset || !selectedMusic.isEmpty
        return t(hasMusic ? "Music" : "Pink-like noise")
    }

    func upcomingText(elapsed: Double) -> String? {
        guard [.playing, .pausing, .paused].contains(state),
              let next = UpcomingStage(program: settings.selectedProgram, elapsed: elapsed,
                                       duration: sessionDurationSeconds, run: planRun) else { return nil }
        let name: String
        switch next.event {
        case .step(let index): name = stageName(index)
        case .betweenSessions: name = t("Between sessions")
        case .nextSession: name = t("Next session")
        case .finish: name = t("End of session")
        }
        var result = String(format: t("%@ in %@"), name, Cycle.time(Double(next.seconds)))
        if let rest = next.restIn {
            result += "  ·  " + String(format: t("%@ in %@"), t("Rest"), Cycle.time(Double(rest)))
        }
        return result
    }
}

struct UpcomingStageView: View {
    @ObservedObject var model: AppModel
    let elapsed: Double

    var body: some View {
        Group {
            if let date = model.planRun?.nextStart {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let time = Cycle.time(ceil(max(0, date.timeIntervalSince(context.date))))
                    Label(String(format: model.t("%@ in %@"), model.t("Next session"), time), systemImage: "clock")
                }
            } else if let text = model.upcomingText(elapsed: elapsed) {
                Label(text, systemImage: "arrow.right.circle")
            }
        }.font(.callout.weight(.medium)).monospacedDigit().fixedSize(horizontal: false, vertical: true)
    }
}
