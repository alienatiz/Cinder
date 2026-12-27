import SwiftUI
import CinderCore

struct DurationPicker: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ActionPicker(model: model)
            HStack(spacing: 12) {
                Text(model.t("Playback duration"))
                DurationControl(model: model, seconds: ceil(model.sessionDurationSeconds))
                Text(model.t(!model.goalSelected && model.settings.selectedPlan.mode == .custom
                    ? "Click the time to set playback duration."
                    : "Choose Custom duration in Quick Play to change this time."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            if model.settings.selectedProgram == .fullCycle {
                Text(model.t("Duration includes rest periods.")).font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}
