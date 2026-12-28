import SwiftUI
import CinderCore

@MainActor struct PlaybackPlanView: View {
    @ObservedObject var model: AppModel
    @State private var timingVisible = false
    @State private var editingSplit = false
    @State private var sessionMinutes = 240
    @State private var restMinutes = 60

    // Goal runs are local to the selected profile and never exported as timed presets.
    private var choices: [PlaybackPlan.Mode?] {
        var options = PlaybackPlan.Mode.allCases.map(Optional.some)
        if model.activeEarphone != nil { options.insert(nil, at: 2) }
        return options
    }
    private var selection: Binding<PlaybackPlan.Mode?> {
        Binding(get: { model.goalSelected ? nil : model.settings.selectedPlan.mode }, set: {
            if let mode = $0 { model.selectPlanMode(mode) } else { model.selectGoal() }
        })
    }

    private var draft: PlaybackPlan { PlaybackPlan(mode: .split40, sessionMinutes: sessionMinutes, restMinutes: restMinutes) }
    private var draftIssue: String? {
        do { try draft.validatePlayback(customMinutes: model.settings.customDurationMinutes, program: model.settings.selectedProgram); return nil }
        catch { return model.t(error.localizedDescription) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: model.error == nil ? 8 : 5) {
            HStack(spacing: 6) {
                Text(model.t("Session plan")).font(.headline)
                InfoHint(summary: model.t("Playback plan tooltip"), text: model.t("Playback plan help") + "\n" + model.t("Goal help"))
                Spacer()
                Button { timingVisible = true } label: {
                    Label(model.t("Time breakdown"), systemImage: "clock")
                }
                .disabled(model.plannedTiming == nil)
                .popover(isPresented: $timingVisible) {
                    if let timing = model.plannedTiming {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(model.t("Time breakdown")).font(.headline)
                            LabeledContent(model.t("Session time"), value: Cycle.time(ceil(timing.sessionSeconds)))
                            LabeledContent(model.t("Signal stages"), value: Cycle.time(ceil(timing.signalSeconds)))
                            LabeledContent(model.t("Cycle rests"), value: Cycle.time(timing.cycleRestSeconds))
                            if !model.goalSelected && model.settings.selectedPlan.mode == .split40 {
                                LabeledContent(model.t("Between sessions"), value: Cycle.time(timing.betweenSessionRestSeconds))
                                LabeledContent(model.t("Including rests"), value: Cycle.time(timing.totalSeconds))
                            }
                            Text(model.t("Session time includes cycle rests. Signal stages exclude those rests, but may contain silence in music. Pauses and preparation delay the estimated finish."))
                                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }.monospacedDigit().padding(18).frame(width: 340)
                    }
                }
            }
            if model.isLocked {
                HStack {
                    Text(model.t(model.goalSelected ? "Until goal" : model.settings.selectedPlan.mode.label))
                    Spacer()
                    if model.goalSelected || model.settings.selectedPlan.mode != .continuous40 {
                        Text(model.planSummary).help(model.planDetail).accessibilityHint(Text(model.planDetail)).foregroundStyle(model.secondaryText).monospacedDigit()
                    }
                }
                if !model.goalSelected && model.settings.selectedPlan.mode == .split40 {
                    Text(String(format: model.t("Play %@, rest %@"),
                                Cycle.time(Double(model.settings.selectedPlan.sessionMinutes * 60)),
                                Cycle.time(Double(model.settings.selectedPlan.restMinutes * 60))))
                        .font(.callout).foregroundStyle(model.secondaryText)
                }
            } else {
                GlassSegmentedPicker(
                    label: model.t("Session plan"), id: "session-plan", values: choices, selection: selection
                ) { model.t($0?.label ?? "Until goal") }
                if model.goalSelected {
                    if let timing = model.goalTiming {
                        HStack {
                            Label(model.t("Signal time") + " " + Cycle.time(ceil(timing.signalSeconds)), systemImage: "target")
                            if timing.cycleRestSeconds > 0 {
                                Text(model.t("Cycle rests") + " " + Cycle.time(timing.cycleRestSeconds)).foregroundStyle(model.secondaryText)
                            }
                        }.font(.callout.monospacedDigit()).help(model.t("Goal help"))
                    }
                } else if model.settings.selectedPlan.mode == .split40 {
                    HStack {
                        Button {
                            sessionMinutes = model.settings.selectedPlan.sessionMinutes
                            restMinutes = model.settings.selectedPlan.restMinutes
                            editingSplit = true
                        } label: {
                            Label(String(format: model.t("Play %@, rest %@"),
                                         Cycle.time(Double(model.settings.selectedPlan.sessionMinutes * 60)),
                                         Cycle.time(Double(model.settings.selectedPlan.restMinutes * 60))), systemImage: "slider.horizontal.3")
                        }
                        Text(model.planSummary).help(model.planDetail).accessibilityHint(Text(model.planDetail)).font(.callout).foregroundStyle(model.secondaryText)
                    }
                } else if model.settings.selectedPlan.mode == .custom {
                    HStack {
                        DurationControl(model: model, seconds: model.settings.durationSeconds)
                        Text(model.t("Click the time to set playback duration.")).font(.callout).foregroundStyle(model.secondaryText)
                    }
                }
            }
        }
        .popover(isPresented: $editingSplit) {
            VStack(alignment: .leading, spacing: 14) {
                Text(model.t("Split 40 hours")).font(.headline)
                Text(model.t("Session duration"))
                DurationFields(minutes: $sessionMinutes, model: model, maximumMinutes: PlaybackPlan.targetMinutes)
                Text(model.t("Rest between sessions"))
                DurationFields(minutes: $restMinutes, model: model, maximumMinutes: PlaybackPlan.maximumRestMinutes)
                if let runs = try? draft.sessions(customMinutes: model.settings.customDurationMinutes),
                   let elapsed = try? draft.elapsedMinutes(customMinutes: model.settings.customDurationMinutes) {
                    Text(String(format: model.t("%d sessions, last one %@"), runs.count, Cycle.time(Double((runs.last ?? 0) * 60))))
                    Text(model.t("Including rests") + " " + Cycle.time(Double(elapsed * 60))).foregroundStyle(model.secondaryText)
                }
                Text(model.t("The next session starts after the rest. Keep the app open; Stop cancels the remaining plan."))
                    .foregroundStyle(model.secondaryText).fixedSize(horizontal: false, vertical: true)
                if let issue = draftIssue { Text(issue).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                HStack {
                    Button(model.t("Cancel")) { editingSplit = false }
                    Spacer()
                    Button(model.t("Apply")) {
                        model.applySplitPlan(sessionMinutes: sessionMinutes, restMinutes: restMinutes)
                        editingSplit = false
                    }.disabled(draftIssue != nil || model.isLocked).keyboardShortcut(.defaultAction)
                }
            }.padding(20).frame(width: 430)
        }
        .onChange(of: model.isLocked) { _, locked in if locked { editingSplit = false } }
    }
}
