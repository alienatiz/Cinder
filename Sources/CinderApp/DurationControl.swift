import SwiftUI
import CinderCore

/// The dial and Settings use the same editor and validation path.
@MainActor struct DurationControl: View {
    @ObservedObject var model: AppModel
    var seconds: Double
    var dial = false
    @State private var editing = false
    @State private var hovering = false
    @State private var draftMinutes = 1800

    private var editable: Bool { !model.isLocked && !model.goalSelected && model.settings.selectedPlan.mode == .custom }
    private var title: String { model.t(dial && model.state.locksSettings ? "Remaining" : "Playback duration") }

    @ViewBuilder private var time: some View {
        if dial {
            VStack(spacing: 10) {
                Text(Cycle.time(ceil(seconds)))
                    .font(.system(size: 40, weight: .semibold, design: .rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: 196)
                HStack(spacing: 4) {
                    Text(title)
                    if editable { Image(systemName: "pencil").accessibilityHidden(true) }
                }.font(.headline).foregroundStyle(model.secondaryText)
            }
        } else {
            Label(Cycle.time(seconds), systemImage: "clock").monospacedDigit()
                .padding(.horizontal, 8).frame(minHeight: 28)
        }
    }

    var body: some View {
        Group {
            if editable {
                Button {
                    draftMinutes = model.settings.durationMinutes
                    editing = true
                } label: {
                    time
                        .background(Color.primary.opacity(hovering ? 0.10 : (dial ? 0 : 0.05)),
                                    in: RoundedRectangle(cornerRadius: 9))
                        .padding(dial ? 0 : 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering = $0 }
                .onDisappear { hovering = false }
                .help(model.t("Click the time to set playback duration."))
                .padding(dial ? 0 : -4)
            } else { time }
        }
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(Cycle.time(ceil(seconds))))
        .popover(isPresented: $editing) {
            VStack(alignment: .leading, spacing: 16) {
                Text(model.t("Playback duration")).font(.headline)
                DurationFields(minutes: $draftMinutes, model: model)
                HStack {
                    ForEach([60, 120, 240, 2400], id: \.self) { minutes in
                        Button("\(minutes / 60) h") { draftMinutes = minutes }.controlSize(.large)
                    }
                }
                if let issue = model.durationIssue(minutes: draftMinutes) {
                    Label(issue, systemImage: "exclamationmark.triangle")
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(model.t("Choose 1 minute to 1000 hours in whole minutes.")).foregroundStyle(.secondary)
                }
                HStack {
                    Button(model.t("Cancel")) { editing = false }
                    Spacer()
                    Button(model.t("Apply")) { model.applyMinutes(draftMinutes); editing = false }
                        .disabled(model.isLocked || !(1...PlaybackDuration.maximumMinutes).contains(draftMinutes))
                        .keyboardShortcut(.defaultAction)
                }
            }.padding(20).frame(width: 360)
        }
        .onChange(of: model.isLocked) { _, locked in if locked { editing = false } }
    }
}

struct DurationFields: View {
    @Binding var minutes: Int
    let model: AppModel
    var maximumMinutes = PlaybackDuration.maximumMinutes
    private var hours: Binding<Int> {
        Binding(get: { minutes / 60 }, set: { value in
            minutes = min(maximumMinutes, max(0, min(maximumMinutes / 60, value)) * 60 + minutes % 60)
        })
    }
    private var minutePart: Binding<Int> {
        Binding(get: { minutes % 60 }, set: { value in
            minutes = min(maximumMinutes, (minutes / 60) * 60 + max(0, min(59, value)))
        })
    }
    var body: some View {
        HStack(spacing: 16) {
            field(model.t("Hours"), value: hours, range: 0...(maximumMinutes / 60))
            field(model.t("Minutes"), value: minutePart, range: 0...59)
                .disabled(minutes >= maximumMinutes && maximumMinutes % 60 == 0)
        }
    }
    private func field(_ title: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).foregroundStyle(.secondary)
            NumberControl(model: model, title: title, value: value, range: range) {
                TextField(title, value: value, format: .number.grouping(.never))
                    .textFieldStyle(.roundedBorder).frame(width: 56).monospacedDigit()
                    .multilineTextAlignment(.center)
                    .accessibilityLabel(Text(title))
            }
        }
    }
}
