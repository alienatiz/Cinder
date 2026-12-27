import SwiftUI
import CinderCore

@MainActor struct MenuQuickPlaySettings: View {
    @ObservedObject var model: AppModel
    @Binding var editingDuration: Bool
    let secondary: Color
    @State private var draftMinutes = 60

    private var durationLabel: String {
        if model.goalSelected { return model.t("Until goal") }
        return model.settings.selectedPlan.mode == .custom
            ? Cycle.time(model.settings.durationSeconds)
            : model.t(model.settings.selectedPlan.mode.label)
    }
    private var draftIssue: String? {
        do {
            let hours = try PlaybackDuration.hours(fromMinutes: draftMinutes)
            var settings = model.settings
            settings.hours = hours
            var plan = settings.selectedPlan; plan.mode = .custom; settings.playbackPlan = plan
            try settings.validatePlayback()
            return nil
        } catch { return model.t(error.localizedDescription) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(model.t("Output device")).foregroundStyle(secondary).fixedSize()
                Spacer(minLength: 10)
                Picker(model.t("Output device"), selection: Binding(get: { model.selectedUID }, set: { model.selectOutput($0) })) {
                    Text(model.t("Select output")).tag("")
                    ForEach(model.devices) { Text($0.name).tag($0.uid) }
                }
                .labelsHidden().help(model.device?.name ?? model.t("Select output"))
                Button(action: model.refreshDevices) { Label(model.t("Refresh"), systemImage: "arrow.clockwise") }
                    .labelStyle(.iconOnly).controlSize(.large).help(model.t("Refresh"))
            }
            HStack {
                Text(model.t("Playback duration")).foregroundStyle(secondary)
                Spacer()
                Menu {
                    ForEach([1, 2, 4, 8], id: \.self) { hours in
                        Button(String(format: model.t("%d-hour session"), hours)) {
                            editingDuration = false
                            model.applyMinutes(hours * 60)
                        }
                    }
                    Button(model.t("40 hours straight")) {
                        editingDuration = false; model.selectPlanMode(.continuous40)
                    }
                    Button(model.t("40 hours in sessions")) {
                        editingDuration = false; model.selectPlanMode(.split40)
                    }
                    if model.activeEarphone != nil {
                        Button(model.t("Until goal")) { editingDuration = false; model.selectGoal() }
                    }
                    Divider()
                    Button(model.t("Custom duration") + "…") {
                        draftMinutes = model.settings.durationMinutes; editingDuration = true
                    }
                } label: {
                    Text(durationLabel).monospacedDigit()
                }
                .fixedSize().accessibilityLabel(Text(model.t("Playback duration")))
                .accessibilityValue(Text(durationLabel))
            }
            if editingDuration {
                DurationFields(minutes: $draftMinutes, model: model)
                if let issue = draftIssue {
                    Text(issue).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Button(model.t("Cancel")) { editingDuration = false }
                    Spacer()
                    Button(model.t("Apply")) {
                        guard !model.isLocked, draftIssue == nil else { return }
                        model.applyMinutes(draftMinutes); editingDuration = false
                    }.disabled(draftIssue != nil)
                }
            } else if model.goalSelected {
                LabeledContent(model.t("Playback duration"), value: model.planSummary)
                    .monospacedDigit().help(model.t("Goal help"))
            } else if model.settings.selectedPlan.mode == .split40 {
                let plan = model.settings.selectedPlan
                HStack {
                    Text(String(format: model.t("Play %@, rest %@"),
                                Cycle.time(Double(plan.sessionMinutes * 60)),
                                Cycle.time(Double(plan.restMinutes * 60))))
                    Spacer(minLength: 6)
                    Text(model.planSummary)
                }
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                .help(model.planDetail).accessibilityHint(Text(model.planDetail))
            }
        }
        .disabled(model.isLocked)
        .onChange(of: model.isLocked) { _, locked in if locked { editingDuration = false } }
        .onChange(of: model.settings) { _, _ in editingDuration = false }
    }
}
