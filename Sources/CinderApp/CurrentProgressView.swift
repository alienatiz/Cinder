import SwiftUI
import CinderCore

@MainActor struct CurrentProgressView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var display: PlaybackDisplay
    @Environment(\.cinderTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    init(model: AppModel) { self.model = model; self.display = model.playbackDisplay }

    private var accent: Color { Color.playbackAccent(theme, scheme) }

    var body: some View {
        let duration = model.sessionDurationSeconds
        let elapsed = display.snapshot.elapsed
        let fraction = min(1, max(0, elapsed / max(duration, 0.000001)))
        let position = model.state == .completed ? max(0, elapsed - 0.001) : elapsed
        let step = Cycle.step(at: position)
        let fullCycle = model.settings.selectedProgram == .fullCycle
        VStack(spacing: 14) {
            ZStack {
                if theme == nil && contrast == .standard {
                    Circle().fill(RadialGradient(colors: [accent.opacity(0.09), .clear], center: .center, startRadius: 22, endRadius: 155))
                }
                SessionRing(progress: fraction, color: accent)
                    .accessibilityHidden(true)
                VStack(spacing: 10) {
                    Image(systemName: model.playbackSymbol)
                        .font(.title).foregroundStyle(accent).accessibilityHidden(true)
                    DurationControl(model: model, seconds: PlaybackDuration.dialSeconds(
                        configuredSeconds: duration, elapsed: elapsed, state: model.state), dial: true)
                }
            }
            .frame(minHeight: 236, idealHeight: 284, maxHeight: 314)

            VStack(spacing: 8) {
                if fullCycle {
                    Text(model.stageName(step)).font(.title2.weight(.semibold))
                    CycleStageButton(model: model, step: step, cycle: Int(position / 3600) + 1, accent: accent)
                } else {
                    Text(model.t(model.settings.selectedProgram.label)).font(.title2.weight(.semibold))
                }
                UpcomingStageView(model: model, elapsed: elapsed)
            }
            HStack {
                metric("Elapsed", Cycle.time(elapsed))
                metric("Current Progress", String(format: "%.1f%%", fraction * 100))
                metric("Total", Cycle.time(duration))
            }
            if let progress = model.planProgress {
                Text(progress).font(.callout).multilineTextAlignment(.center)
                    .help(model.completedSessions)
                    .accessibilityHint(Text(progress == model.completedSessions ? "" : model.completedSessions))
            }
            if model.state.locksSettings || elapsed > 0 || model.planRun?.nextStart != nil {
                VStack(spacing: 4) {
                    if fullCycle {
                        Text(model.t("Signal stages") + " " + Cycle.time(display.snapshot.sound)).monospacedDigit()
                    }
                    if let end = model.estimatedPlanEnd(at: Date()) {
                        Text(model.t("Estimated plan finish") + " " + model.sessionDate(end))
                    }
                }.font(.callout).foregroundStyle(model.secondaryText)
            }
        }.frame(maxWidth: .infinity).padding(.horizontal, 26)
    }

    private func metric(_ name: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(model.t(name)).font(.callout).foregroundStyle(model.secondaryText)
            Text(value).font(.headline.monospacedDigit())
        }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

@MainActor struct CycleStageButton: View {
    @ObservedObject var model: AppModel
    let step: Int
    let cycle: Int
    let accent: Color
    @State private var showingStages = false

    private var title: String { "\(model.t("Cycle")) \(cycle)" }
    private var progress: String { "\(step + 1)/\(Cycle.seconds.count)" }

    var body: some View {
        Button { showingStages.toggle() } label: {
            VStack(spacing: 8) {
                HStack(spacing: 5) {
                    Text(progress).monospacedDigit()
                    Image(systemName: "info.circle")
                }
                .foregroundStyle(model.secondaryText)
                .help(title)
                HStack(spacing: 5) {
                    ForEach(Cycle.seconds.indices, id: \.self) { index in
                        Capsule().fill(index == step ? accent : Color.secondary.opacity(0.25))
                            .frame(height: index == step ? 8 : 4)
                            .frame(height: 18).contentShape(Rectangle())
                            .help(model.stageName(index) + " " + Cycle.time(Double(Cycle.seconds[index])))
                    }
                }
            }
            .frame(minHeight: 42).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(progress + " " + model.stageName(step) + " " + Cycle.time(Double(Cycle.seconds[step])))
        .popover(isPresented: $showingStages) {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.headline)
                ForEach(Cycle.seconds.indices, id: \.self) { index in
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.right")
                            .opacity(index == step ? 1 : 0).accessibilityHidden(true)
                        Text("\(index + 1). " + model.stageName(index))
                        Spacer(minLength: 16)
                        Text(Cycle.time(Double(Cycle.seconds[index]))).monospacedDigit()
                    }
                    .fontWeight(index == step ? .semibold : .regular)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(index == step ? .isSelected : [])
                }
            }
            .fixedSize().padding(16)
            .onExitCommand { showingStages = false }
        }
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
