import SwiftUI
import CinderCore
import CinderPlatform

extension AppModel {
    static func sampleRateText(_ rate: Double) -> String {
        (rate / 1000).formatted(.number.precision(.fractionLength(0...6))) + " kHz"
    }

    var deviceRateText: String? {
        guard device != nil, let rate = outputDetails?.sampleRate, rate.isFinite, rate > 0 else { return nil }
        return Self.sampleRateText(rate)
    }

    var outputSummary: String? {
        guard let device else { return nil }
        let channels = outputDetails?.outputChannels.map { String(format: t("%d ch"), $0) }
        let parts = [device.connectionLabel == "Not reported" ? nil : t(device.connectionLabel),
                     deviceRateText, channels].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "  ")
    }

    func signalName(at elapsed: Double) -> String {
        if checkingOutput { return outputCheckLabel }
        if planRun?.nextStart != nil { return t("Between sessions") }
        let program = settings.selectedProgram
        if program == .fullCycle, state.locksSettings {
            return stageName(Cycle.step(at: elapsed))
        }
        if program == .music, settings.selectedMusicSource == .preset {
            return settings.selectedMusicPreset.label
        }
        return t(program.label)
    }
}

@MainActor struct DeviceView: View {
    @ObservedObject var model: AppModel
    @State private var deviceDetails = false
    @State private var routeHistory = false
    @State private var references = false

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 12) {
                    Panel(title: model.t("Output device"), compact: true, accessory: {
                        Button { routeHistory = true } label: {
                            Label(model.t("Output changes"), systemImage: "clock.arrow.circlepath")
                        }
                        .help(model.t("Output changes help"))
                        .popover(isPresented: $routeHistory) { OutputRouteHistory(model: model) }
                        if model.device != nil {
                            Button(model.t("Device details…")) { deviceDetails = true }
                        }
                    }) {
                        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                            GridRow {
                                Label("Cinder", systemImage: "pin.fill")
                                    .help(model.t("Pinned output help"))
                                    .accessibilityHint(model.t("Pinned output help"))
                                if model.isLocked, let device = model.device {
                                    Text(device.name).font(.headline)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .textSelection(.enabled).help(device.name)
                                } else {
                                    DevicePicker(model: model).labelsHidden()
                                }
                                OutputCheckButton(model: model)
                            }
                            GridRow {
                                Label("macOS", systemImage: "speaker.wave.2")
                                Text(model.systemOutputName).textSelection(.enabled)
                                    .help(model.systemOutputName)
                                    .gridCellUnsizedAxes(.horizontal)
                                    .gridCellColumns(2)
                            }
                            .foregroundStyle(.secondary)
                            .accessibilityElement(children: .combine)
                        }
                        .lineLimit(1).truncationMode(.middle)
                        if let device = model.device {
                            Divider()
                            HStack(alignment: .top, spacing: 12) {
                                metric("Connection", model.t(device.connectionLabel))
                                metric("Device rate", model.deviceRateText)
                                metric("Output channels", model.outputDetails?.outputChannels.map(String.init))
                            }
                            RateStatus(model: model)
                        } else {
                            Text(model.t("Choose an output to see its connection and audio format."))
                                .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                        }
                    }
                    Panel(title: model.t("Playback details"), compact: true) {
                        SignalRow(model: model, display: model.playbackDisplay)
                        if model.audiophile {
                            OutputInfoRow(model: model, title: "Cinder format", value: model.t("32-bit float stereo PCM"))
                            if let rate = model.renderSampleRate {
                                OutputInfoRow(model: model, title: "Render rate", value: AppModel.sampleRateText(rate))
                            }
                        }
                        Divider()
                        HStack {
                            Text(model.t("Earphone profile"))
                            Spacer()
                            EarphoneButton(model: model)
                        }
                        if let profile = model.activeEarphone {
                            let time = Cycle.time(profile.signalSeconds) + " / " + Cycle.time(profile.targetSeconds)
                            OutputInfoRow(model: model, title: "Signal time", value: time)
                            ProgressView(value: profile.progress)
                                .accessibilityLabel(model.t("Signal time target"))
                                .accessibilityValue(time)
                        }
                    }
                    Panel(title: model.t("Reference specifications"), compact: true, accessory: {
                        Button(model.t("View specifications…")) { references = true }
                    }) {
                        let name = model.macProfile?.name ?? model.t("Mac information")
                        Label(name, systemImage: name.hasPrefix("MacBook") ? "laptopcomputer" : "desktopcomputer")
                        if let dac = model.selectedDAC {
                            OutputInfoRow(model: model, title: "DAC profile", value: dac.name)
                        }
                    }
                }.frame(maxWidth: .infinity)
                VStack(spacing: 12) {
                    DigitalOutputView(model: model, detailed: true)
                    GainPresetView(model: model)
                }.frame(maxWidth: .infinity)
            }
            if !model.message.isEmpty {
                Text(model.message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(2).help(model.message)
            }
        }
        .onAppear { model.refreshOutputInfo() }
        .sheet(isPresented: $deviceDetails) {
            DetailSheet(title: model.t("Device information"), done: model.t("Done")) {
                OutputDeviceInfoView(model: model)
            }
        }
        .sheet(isPresented: $references) {
            DetailSheet(title: model.t("Reference specifications"), done: model.t("Done")) {
                OutputReferenceView(model: model)
            }
        }
    }

    private func metric(_ label: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(model.t(label)).font(.callout)
            Text(value ?? model.t("Not reported")).font(.title3.weight(.semibold)).monospacedDigit()
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct RateStatus: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if let problem = model.outputProblem {
            Label(problem, systemImage: "exclamationmark.triangle")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
        } else if let plan = model.outputPlan {
            let automatic = model.playbackRate(automatic: true)
            let temporary = model.temporaryRate != nil
            let offerChoice = !temporary && PlaybackRate.offersChoice(plan.device) && automatic?.converted == false
            let render = model.renderSampleRate ?? plan.render
            let converted = render != plan.device
            HStack(spacing: 6) {
                if temporary {
                    Label(model.t("Temporary rate"), systemImage: "timer")
                } else if offerChoice {
                    GlassSegmentedPicker(label: model.t("Playback processing"), id: "rate-mode",
                                         values: [false, true], selection: Binding(
                                            get: { model.compatibility }, set: { model.setCompatibility($0) }
                                         )) { model.t($0 ? "Compatibility mode" : "Match device") }
                        .disabled(model.isLocked)
                } else {
                    Label(model.t(converted ? "Automatic conversion" : "Matched rate"),
                          systemImage: converted ? "arrow.right.arrow.left" : "checkmark.circle")
                }
                InfoHint(summary: model.t("Rate tooltip"),
                         text: model.t(temporary ? "One run help" : offerChoice ? "Rate mode help" :
                                       (converted ? "Automatic rate help" : "Matched rate help")))
                Spacer(minLength: 0)
                if converted {
                    let path = AppModel.sampleRateText(render) + " → " + AppModel.sampleRateText(plan.device)
                    Text(path).monospacedDigit().lineLimit(1).help(path)
                        .accessibilityLabel(Text(String(format: model.t("Rate path"), AppModel.sampleRateText(render),
                                                      AppModel.sampleRateText(plan.device))))
                }
                let choices = model.temporaryChoices
                if temporary || !choices.isEmpty {
                    Menu {
                        Text(model.t("One run label"))
                        ForEach(choices, id: \.self) { rate in
                            Button { model.chooseTemporaryRate(rate) } label: {
                                let title = AppModel.sampleRateText(rate)
                                if model.temporaryRate?.render == rate {
                                    Label(title, systemImage: "checkmark")
                                } else {
                                    Text(title)
                                }
                            }
                        }
                        if temporary {
                            Divider()
                            Button(model.t("Restore rate")) { model.chooseTemporaryRate(nil) }
                        }
                    } label: {
                        if temporary {
                            Text(model.t("Change rate"))
                        } else if converted {
                            Label(model.t("One run label"), systemImage: "slider.horizontal.3").labelStyle(.iconOnly)
                        } else {
                            Text(model.t("Temporary rate"))
                        }
                    }
                    .fixedSize()
                    .help(model.t("One run help"))
                    .accessibilityLabel(model.t("One run label"))
                    .disabled(model.isLocked)
                }
            }
            .font(.callout)
        } else {
            Label(model.t("Rate checked at start"), systemImage: "questionmark.circle")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}

private struct SignalRow: View {
    @ObservedObject var model: AppModel
    @ObservedObject var display: PlaybackDisplay

    var body: some View {
        OutputInfoRow(model: model, title: model.checkingOutput ? "Output check" : "Action",
                      value: model.signalName(at: display.snapshot.elapsed))
    }
}

@MainActor private struct OutputInfoRow: View {
    @ObservedObject var model: AppModel
    @Environment(\.cinderTheme) private var theme
    let title: String
    let value: String?
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(model.t(title)).foregroundStyle(theme.map { Color(hex: $0.colors["text.secondary"]!) } ?? .primary)
            Spacer(minLength: 12)
            Text(value ?? model.t("Not reported")).monospacedDigit().multilineTextAlignment(.trailing)
                .lineLimit(2).textSelection(.enabled).help(value ?? model.t("Not reported"))
        }.accessibilityElement(children: .combine)
    }
}

@MainActor struct OutputDeviceInfoView: View {
    @ObservedObject var model: AppModel
    private var availableRates: String {
        guard let ranges = model.outputDetails?.availableSampleRates, !ranges.isEmpty else { return model.t("Not reported") }
        return ranges.map { range in
            let lower = AppModel.sampleRateText(range.lowerBound)
            return range.lowerBound == range.upperBound ? lower : lower + " … " + AppModel.sampleRateText(range.upperBound)
        }.joined(separator: "  ")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let device = model.device {
                HStack {
                    Text(device.name).font(.title3.weight(.semibold))
                    Spacer()
                    Button(model.t("Refresh"), action: model.refreshOutputInfo)
                }
                HStack(alignment: .top, spacing: 16) {
                    Panel(title: model.t("Device information")) {
                        OutputInfoRow(model: model, title: "Connection", value: model.t(device.connectionLabel))
                        OutputInfoRow(model: model, title: "Manufacturer", value: model.outputDetails?.manufacturer)
                        OutputInfoRow(model: model, title: "Current sample rate", value: model.deviceRateText)
                        OutputInfoRow(model: model, title: "Device output channels", value: model.outputDetails?.outputChannels.map(String.init))
                        Divider()
                        Text(model.t("Device-supported sample rates")).font(.headline)
                        Text(availableRates).textSelection(.enabled).lineLimit(5).help(availableRates)
                        Text(model.t("Rate range help")).foregroundStyle(.secondary)
                        Text(model.t("Device identifier")).font(.headline)
                        Text(device.uid).font(.callout.monospaced()).textSelection(.enabled).lineLimit(3).help(device.uid)
                        Text(model.t("Device information is reported by macOS. It does not measure sound pressure, analog voltage or a Bluetooth codec."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    OutputVerificationView(model: model).id(device.uid)
                }
            } else {
                Text(model.t("Choose an output to see its connection and audio format.")).foregroundStyle(.secondary)
            }
        }
    }
}

@MainActor private struct OutputReferenceView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            Panel(title: model.t("DAC profile"), compact: true) {
                Picker(model.t("DAC profile"), selection: $model.dacSelection) {
                    Text(model.t("No reference profile")).tag("")
                    ForEach(model.dacProfiles) { profile in Text(profile.name).tag(profile.name) }
                }.labelsHidden().disabled(model.isLocked)
                if let profile = model.selectedDAC {
                    Text(profile.specification).textSelection(.enabled)
                    if let url = URL(string: profile.source) { Link(model.t("Specification source"), destination: url) }
                }
                Text(model.t("Reference profiles are selected manually; they are not detected device information."))
                Button(model.t("Save connected device"), action: model.saveConnectedDevice).disabled(model.device == nil)
                if !model.message.isEmpty { Text(model.message).foregroundStyle(.secondary).textSelection(.enabled) }
            }
            Panel(title: model.t("Mac information"), compact: true) {
                Text(model.macProfile?.name ?? model.modelIdentifier).font(.headline)
                Text(PlatformCompatibility.osDescription)
                    .help(model.modelIdentifier).accessibilityHint(Text(model.modelIdentifier))
                Text(model.macProfile?.output ?? model.t("Unknown output specifications.")).textSelection(.enabled)
                if let source = model.macProfile?.source, let url = URL(string: source) { Link(model.t("Specification source"), destination: url) }
                Text(model.t("Published specifications are not measured sound pressure or current analog voltage."))
            }
        }
    }
}
