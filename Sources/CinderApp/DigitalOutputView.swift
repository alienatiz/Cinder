import SwiftUI
import CinderCore

@MainActor struct DigitalOutputView: View {
    @ObservedObject var model: AppModel
    @Environment(\.cinderTheme) private var theme
    var detailed = false
    @State private var showPresets = false
    private var gain: Binding<Double> {
        Binding(get: { model.settings.gainDB }, set: { model.setGain($0) })
    }
    var body: some View {
        Panel(title: model.t("Digital Output"), compact: true, accessory: {
            GlassSegmentedPicker(
                label: model.t("Meter display"), id: "meter-display",
                values: [false, true], selection: $model.showsSpectrum
            ) { $0 ? model.t("Spectrum") : "Peak/RMS" }
        }) {
            VStack(spacing: 0) {
                if model.showsSpectrum {
                    SpectrumView(model: model)
                } else {
                    DigitalMeter(display: model.checkingOutput ? model.checkDisplay : model.playbackDisplay,
                                 needle: model.needle)
                        .help(model.t("Digital level before system volume; not measured sound pressure."))
                }
            }
            .frame(height: 72)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(theme.map { Color(hex: $0.colors["meter.background"]!) } ?? .clear,
                        in: RoundedRectangle(cornerRadius: 12))
            Divider()
            if model.checkingOutput {
                LabeledContent(model.outputCheckLabel, value: GainPolicy.display(GainPolicy.outputCheck(model.settings.gainDB)))
            } else if detailed {
                HStack {
                    Text(model.t("App gain")).font(.headline)
                    Slider(value: gain, in: GainPolicy.minimum...max(GainPolicy.minimum + 1, model.maximumAppGain), step: 1)
                        .accessibilityLabel(model.t("App gain"))
                        .disabled(model.gainControlsDisabled || model.maximumAppGain == GainPolicy.minimum)
                    TextField(model.t("App gain"), value: gain, format: .number.precision(.fractionLength(0...2)))
                        .frame(width: 70)
                        .disabled(model.gainControlsDisabled)
                    Text("dB")
                    let amplitude = model.t("Signal amplitude") +
                        String(format: " %.2f%%", pow(10, model.settings.gainDB / 20) * 100)
                    InfoHint(summary: amplitude, text: model.t("Gain help") + "\n" + amplitude)
                }
                HStack(spacing: 8) {
                    ForEach([-2, -1, 1, 2], id: \.self) { step in
                        GainStepButton(model: model, step: step)
                    }
                    Spacer(minLength: 8)
                    Button(model.t("Save as default"), action: model.saveGainDefault).help(model.t("Save current gain as the default for Reset and the next launch."))
                    Button(model.t("Reset"), action: model.resetAppGain).help(model.resetGainDescription)
                }.disabled(model.gainControlsDisabled)
                HStack {
                    if model.activeEarphone?.maximumGainDB != nil {
                        Label(GainPolicy.display(model.maximumAppGain), systemImage: "lock")
                            .help(model.t("Gain limit tooltip")).accessibilityLabel(model.t("Maximum app gain"))
                            .accessibilityValue(GainPolicy.display(model.maximumAppGain))
                    }
                    Spacer()
                    Text(model.resetGainDescription)
                }.font(.callout).monospacedDigit()
            } else {
                HStack(spacing: 10) {
                    Text(model.t("App gain")).font(.headline)
                    GainStepButton(model: model, step: -1, iconOnly: true)
                    Text(GainPolicy.display(model.settings.gainDB)).monospacedDigit().frame(minWidth: 80)
                    GainStepButton(model: model, step: 1, iconOnly: true)
                    Spacer()
                    Button(model.t("Gain Presets")) { showPresets = true }
                        .disabled(model.gainControlsDisabled)
                        .popover(isPresented: $showPresets) {
                            GainPresetView(model: model).frame(width: 470)
                        }
                }
            }
            if !model.checkingOutput {
                Divider()
                BandBoostControl(model: model)
            }
            if detailed && !model.checkingOutput {
                Text(model.t("Digital level before system volume; not measured sound pressure."))
                    .font(.callout).foregroundStyle(model.secondaryText)
            }
        }
    }
}

private struct GainStepButton: View {
    @ObservedObject var model: AppModel
    let step: Int
    var iconOnly = false

    var body: some View {
        let current = model.settings.gainDB
        let label = (step > 0 ? "+" : "−") + String(abs(step)) + " dB"
        let action = model.t("App gain") + " " + label
        Button { model.adjustGain(Double(step)) } label: {
            Group {
                if iconOnly {
                    Image(systemName: step > 0 ? "plus" : "minus").font(.body.weight(.semibold))
                } else {
                    Text(label).monospacedDigit().fixedSize()
                }
            }
            .frame(width: iconOnly ? 36 : 56, height: 30)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            .padding(4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.disabled)
        .accessibilityLabel(Text(action))
        .accessibilityValue(Text(GainPolicy.display(current)))
        .help(action)
        .disabled(model.gainControlsDisabled || (step < 0 ? current <= GainPolicy.minimum : current >= model.maximumAppGain))
        .padding(-4)
    }
}

struct BandBoostControl: View {
    @ObservedObject var model: AppModel
    private var boost: BandBoost { model.boost }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(model.t("Band boost")).font(.headline)
                GlassSegmentedPicker(
                    label: model.t("Band boost"), id: "band-boost", values: BandBoost.Band.allCases,
                    selection: Binding(
                        get: { boost.band },
                        set: { model.setBoost(BandBoost($0, db: boost.db)) }
                    )
                ) { model.t($0.label) }
                .disabled(!model.canAdjustBoost)
                Spacer(minLength: 0)
                InfoHint(summary: model.t("Band boost tooltip"), text: model.t("Band boost help"))
            }
            if boost.band == .off {
                Text(model.t(model.activeEarphone?.maximumGainDB != nil ? "Gain limit tooltip" : (model.canAdjustBoost ? "Choose a band to boost it by 1 to 6 dB." : "Start playback to adjust a band.")))
                    .font(.callout).foregroundStyle(model.secondaryText)
            } else {
                HStack(spacing: 10) {
                    Text(boost.band.frequency).monospacedDigit()
                    Slider(value: Binding(
                        get: { Double(max(1, boost.db)) },
                        set: { model.setBoost(BandBoost(boost.band, db: Int($0.rounded()))) }
                    ), in: Double(BandBoost.levels.lowerBound)...Double(max(2, model.maximumBoost)), step: 1)
                        .accessibilityLabel(model.t("Band boost"))
                        .accessibilityValue("+\(boost.db) dB")
                    Picker(model.t("Band boost"), selection: Binding(
                        get: { boost.db },
                        set: { model.setBoost(BandBoost(boost.band, db: $0)) }
                    )) {
                        ForEach(BandBoost.levels.filter { $0 <= model.maximumBoost }, id: \.self) { level in
                            Text("+\(level) dB").tag(level)
                        }
                    }
                    .labelsHidden().pickerStyle(.menu).controlSize(.large).fixedSize()
                }
                .disabled(!model.canAdjustBoost || model.maximumBoost <= 1)
            }
        }
    }
}
