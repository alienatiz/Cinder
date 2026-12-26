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
                    Slider(value: gain, in: GainPolicy.minimum...GainPolicy.maximum, step: 1)
                        .accessibilityLabel(model.t("App gain"))
                    TextField(model.t("App gain"), value: gain, format: .number.precision(.fractionLength(0...2)))
                        .frame(width: 70)
                    Text("dB")
                }.disabled(model.gainControlsDisabled)
                HStack(spacing: 6) {
                    Text(model.t("App gain") + " " + GainPolicy.display(model.settings.gainDB)).monospacedDigit().fixedSize()
                    Spacer(minLength: 0)
                    ForEach([-2, -1, 1, 2], id: \.self) { step in
                        Button("\(step > 0 ? "+" : "−")\(abs(step)) dB") { model.adjustGain(Double(step)) }
                            .disabled(step < 0 ? model.settings.gainDB <= GainPolicy.minimum : model.settings.gainDB >= GainPolicy.maximum)
                    }
                    Button(model.t("Save"), action: model.saveGainDefault).help(model.t("Save current gain as the default for Reset and the next launch."))
                    Button(model.t("Reset"), action: model.resetAppGain).help(model.resetGainDescription)
                }.controlSize(.small).disabled(model.gainControlsDisabled)
                Text(model.resetGainDescription).font(.caption).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 10) {
                    Text(model.t("App gain")).font(.headline)
                    Text(GainPolicy.display(model.settings.gainDB)).monospacedDigit()
                    Stepper(model.t("App gain"), onIncrement: { model.adjustGain(1) }, onDecrement: { model.adjustGain(-1) })
                        .labelsHidden().accessibilityValue(GainPolicy.display(model.settings.gainDB))
                        .disabled(model.gainControlsDisabled)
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
                HStack(spacing: 6) {
                    Text(model.t("Signal amplitude") + String(format: " · %.2f%%", pow(10, model.settings.gainDB / 20) * 100)).monospacedDigit()
                    InfoHint(text: model.t("Manual app gain: −60 to 0 dB. New settings start at −30 dB; this is not an SPL calibration.") + "\n" + model.t("Digital amplitude relative to unity. DAC hardware gain and filters are controlled on the device or in its manufacturer app."))
                }.font(.caption).foregroundStyle(.secondary)
                Text(model.t("Digital level before system volume; not measured sound pressure."))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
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
                InfoHint(text: model.t("Band boost help"))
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
