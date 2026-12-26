import SwiftUI
import CinderCore

@MainActor struct CurrentProgressView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var display: PlaybackDisplay
    @Environment(\.cinderTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    init(model: AppModel) { self.model = model; self.display = model.playbackDisplay }

    private var ember: Color {
        if let theme { return Color(hex: theme.colors["accent"]!) }
        return .ember(for: scheme)
    }

    var body: some View {
        let duration = model.sessionDurationSeconds
        let elapsed = display.snapshot.elapsed
        let fraction = min(1, max(0, elapsed / duration))
        let position = model.state == .completed ? max(0, elapsed - 0.001) : elapsed
        let step = Cycle.step(at: position)
        let fullCycle = model.settings.selectedProgram == .fullCycle
        VStack(spacing: 14) {
            ZStack {
                if theme == nil && contrast == .standard {
                    Circle().fill(RadialGradient(colors: [ember.opacity(0.09), .clear], center: .center, startRadius: 22, endRadius: 155))
                }
                SessionRing(progress: fraction, color: ember)
                    .accessibilityHidden(true)
                VStack(spacing: 10) {
                    Image(systemName: model.playbackSymbol)
                        .font(.title).foregroundStyle(ember).accessibilityHidden(true)
                    DurationControl(model: model, seconds: PlaybackDuration.dialSeconds(
                        configuredSeconds: duration, elapsed: elapsed, state: model.state), dial: true)
                    HStack(spacing: 4) {
                        Text(model.t(model.state.locksSettings ? "Remaining" : "Playback duration"))
                        if !model.isLocked && model.settings.selectedPlan.mode == .custom {
                            Image(systemName: "pencil").accessibilityHidden(true)
                        }
                    }.font(.headline).foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 236, idealHeight: 284, maxHeight: 314)

            VStack(spacing: 8) {
                if fullCycle {
                    Text(model.t(Cycle.names[step])).font(.title2.weight(.semibold))
                    Text("\(model.t("Cycle")) \(Int(position / 3600) + 1) · \(step + 1)/6")
                        .foregroundStyle(.secondary).monospacedDigit()
                    HStack(spacing: 5) {
                        ForEach(Cycle.seconds.indices, id: \.self) { index in
                            let description = model.t(Cycle.names[index]) + " · " + Cycle.time(Double(Cycle.seconds[index]))
                            Capsule().fill(index == step ? ember : Color.secondary.opacity(0.25))
                                .frame(height: index == step ? 8 : 4)
                                .frame(height: 18).contentShape(Rectangle())
                                .help(description)
                                .accessibilityElement().accessibilityLabel(description)
                                .accessibilityAddTraits(index == step ? .isSelected : [])
                        }
                    }
                } else {
                    Text(model.t(model.settings.selectedProgram.label)).font(.title2.weight(.semibold))
                }
            }
            HStack {
                metric("Elapsed", Cycle.time(elapsed))
                metric("Current Progress", String(format: "%.1f%%", fraction * 100))
                metric("Total", Cycle.time(duration))
            }
            if let progress = model.planProgress {
                Text(progress).font(.callout).multilineTextAlignment(.center)
            }
            if model.state.locksSettings || elapsed > 0 || model.planRun?.nextStart != nil {
                VStack(spacing: 4) {
                    if fullCycle {
                        Text(model.t("Signal stages") + " · " + Cycle.time(display.snapshot.sound)).monospacedDigit()
                    }
                    if let end = model.estimatedPlanEnd(at: Date()) {
                        Text(model.t("Estimated plan finish") + " · " + end.formatted(
                            Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Locale(identifier: model.language))))
                    }
                }.font(.callout).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity).padding(.horizontal, 26)
    }

    private func metric(_ name: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(model.t(name)).font(.callout).foregroundStyle(.secondary)
            Text(value).font(.headline.monospacedDigit())
        }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

private struct SessionRing: View {
    let progress: Double
    let color: Color
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(contrast == .increased ? 0.45 : 0.17), lineWidth: 11)
            Circle().trim(from: 0, to: progress)
                .stroke(color, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Circle().trim(from: 0, to: 0.0001)
                .stroke(color, style: StrokeStyle(lineWidth: 13, lineCap: .round))
                .rotationEffect(.degrees(360 * progress - 90))
            Circle().stroke(.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 4, dash: [1.3, 6]))
                .padding(14)
        }.padding(8)
    }
}
