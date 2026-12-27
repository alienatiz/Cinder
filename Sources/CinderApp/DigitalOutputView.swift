import SwiftUI
import CinderCore

@MainActor struct DigitalOutputView: View {
    @ObservedObject var model: AppModel
    var detailed = false
    @State private var showPresets = false
    private var gain: Binding<Double> {
        Binding(get: { model.settings.gainDB }, set: { model.setGain($0) })
    }
    var body: some View {
        Panel(title: model.t("Digital Output"), compact: true, accessory: {
            Picker(model.t("Meter display"), selection: $model.showsSpectrum) {
                Text("Peak/RMS").tag(false)
                Text(model.t("Spectrum")).tag(true)
            }.labelsHidden().pickerStyle(.segmented).fixedSize()
        }) {
            if model.showsSpectrum {
                SpectrumView(model: model)
            } else {
                DigitalMeter(display: model.checkingOutput ? model.checkDisplay : model.playbackDisplay, needle: model.needle)
                    .help(model.t("Digital level before system volume; not measured sound pressure."))
            }
            Divider()
            if model.checkingOutput {
                LabeledContent(model.outputCheckLabel, value: GainPolicy.display(GainPolicy.outputCheck(model.settings.gainDB)))
            } else if detailed {
                HStack {
                    Text(model.t("App gain")).font(.headline)
                    Slider(value: gain, in: GainPolicy.minimum...GainPolicy.maximum, step: 1)
                        .accessibilityLabel(model.t("App gain"))
                        .disabled(model.gainControlsDisabled)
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
                Text(model.resetGainDescription).font(.callout).monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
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
                    .font(.callout).foregroundStyle(.secondary)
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
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.disabled)
        .accessibilityLabel(Text(action))
        .accessibilityValue(Text(GainPolicy.display(current)))
        .help(action)
        .disabled(model.gainControlsDisabled || (step < 0 ? current <= GainPolicy.minimum : current >= GainPolicy.maximum))
    }
}

private struct BandBoostControl: View {
    @ObservedObject var model: AppModel
    private var boost: BandBoost { model.boost }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(model.t("Band boost")).font(.headline)
                Picker(model.t("Band boost"), selection: Binding(
                    get: { boost.band },
                    set: { model.setBoost(BandBoost($0, db: boost.db)) }
                )) {
                    ForEach(BandBoost.Band.allCases, id: \.self) { band in
                        Text(model.t(band.label)).tag(band)
                    }
                }.pickerStyle(.segmented).labelsHidden().disabled(!model.canAdjustBoost)
                Spacer(minLength: 0)
                InfoHint(summary: model.t("Band boost tooltip"), text: model.t("Band boost help"))
            }
            if boost.band == .off {
                Text(model.t(model.canAdjustBoost ? "Choose a band to boost it by 1 to 6 dB." : "Start playback to adjust a band."))
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                HStack {
                    Text(boost.band.frequency).monospacedDigit()
                    Slider(value: Binding(
                        get: { Double(max(1, boost.db)) },
                        set: { model.setBoost(BandBoost(boost.band, db: Int($0.rounded()))) }
                    ), in: Double(BandBoost.levels.lowerBound)...Double(BandBoost.levels.upperBound), step: 1)
                        .accessibilityLabel(model.t("Band boost"))
                        .accessibilityValue("+\(boost.db) dB")
                        .disabled(!model.canAdjustBoost)
                    Text("+\(boost.db) dB").monospacedDigit()
                }
            }
        }
    }
}
