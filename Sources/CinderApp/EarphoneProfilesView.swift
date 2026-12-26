import SwiftUI
import CinderCore

struct EarphoneButton: View {
    @ObservedObject var model: AppModel
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            Label(model.activeEarphone?.name ?? model.t("Earphones"), systemImage: "headphones")
                .lineLimit(1).truncationMode(.middle).frame(maxWidth: 148)
        }
        .help(model.t("Earphone profiles"))
        .popover(isPresented: $showing) {
            EarphoneProfilesView(model: model) { showing = false }
                .frame(width: 422).padding(20)
        }
    }
}

struct EarphonePicker: View {
    @ObservedObject var model: AppModel
    @Binding var pending: GainPresetConfirmation?

    var body: some View {
        Picker(model.t("Earphones"), selection: Binding(
            get: { model.earphones.selectedID }, set: { pending = model.selectEarphone($0) }
        )) {
            Text(model.t("No profile")).tag(UUID?.none)
            ForEach(model.earphones.profiles) { profile in
                Text(profile.name).tag(Optional(profile.id))
            }
        }.disabled(!model.canChangeEarphones)
    }
}

struct EarphoneProfilesView: View {
    @ObservedObject var model: AppModel
    var onApply: () -> Void = {}
    @State private var editing = false
    @State private var editingID: UUID?
    @State private var deleting: EarphoneProfile?
    @State private var name = ""
    @State private var minutes = PlaybackPlan.targetMinutes
    @State private var capture = false
    @State private var gainPresetID: String?
    @State private var saveCurrentGain = false
    @State private var presetName = ""
    @State private var pending: GainPresetConfirmation?
    @State private var issue: String?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.cinderTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(model.t("Earphone profiles"), systemImage: "headphones")
                    .font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                if !editing {
                    Button { edit(nil) } label: {
                        Label(model.t("Add profile"), systemImage: "plus")
                    }.disabled(!model.canChangeEarphones)
                }
            }
            if editing {
                editor
            } else {
                if !model.earphones.profiles.isEmpty {
                    EarphonePicker(model: model, pending: $pending).labelsHidden()
                }
                if let profile = model.activeEarphone {
                    progress(profile)
                    Divider()
                    if profile.gainPresetID != nil {
                        if let preset = model.linkedGainPreset {
                            HStack(spacing: 8) {
                                Text(model.t("Gain preset")).foregroundStyle(.secondary).fixedSize()
                                Text(preset.name).lineLimit(1).truncationMode(.middle).help(preset.name)
                                Spacer(minLength: 0)
                                Text(GainPolicy.display(preset.gainDB)).monospacedDigit().fixedSize()
                                if model.earphoneGainConfirmation != nil {
                                    Button(model.t("Apply gain…")) { pending = model.earphoneGainConfirmation }
                                        .fixedSize()
                                }
                            }
                            if model.device == nil {
                                Text(model.t("Select an output device first.")).font(.callout)
                            }
                        } else {
                            Label(model.t("Linked gain preset unavailable"), systemImage: "exclamationmark.triangle")
                                .font(.callout).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    setup(profile)
                } else {
                    Text(model.t("Choose a profile to track signal time for one pair of earphones."))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(model.t("Earphone tracking help")).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let warning = model.historyError {
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: model.canChangeEarphones) { _, enabled in
            if !enabled { editing = false; deleting = nil }
        }
        .modifier(GainPresetPrompt(model: model, pending: $pending))
        .alert(model.t("Delete earphone profile?"), isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { profile in
            Button(model.t("Delete"), role: .destructive) { model.deleteEarphone(profile.id) }
            Button(model.t("Cancel"), role: .cancel) { }
        } message: { profile in
            Text(profile.name + "\n" + model.t("This removes the target and total. Session history stays on this Mac."))
        }
    }

    private func progress(_ profile: EarphoneProfile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(model.t("Signal time")).font(.headline)
                Spacer()
                Text(profile.progress >= 1 ? model.t("Target reached") : "\(Int(profile.progress * 100))%")
                    .font(.headline.monospacedDigit())
            }
            ProgressView(value: profile.progress)
                .tint(theme.map { Color(hex: $0.colors["accent"]!) } ?? .ember(for: scheme))
                .accessibilityLabel(model.t("Signal time target"))
            Text(Cycle.time(profile.signalSeconds) + " / " + Cycle.time(profile.targetSeconds))
                .font(.title2.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private func setup(_ profile: EarphoneProfile) -> some View {
        let setup = profile.setup
        let plan = setup.plan
        return VStack(alignment: .leading, spacing: 8) {
            Text(model.t("Saved setup")).font(.headline)
            Text(model.t(setup.program.label) + " · " + model.t(plan.mode.label))
            if plan.mode == .split40 {
                Text(String(format: model.t("Session %@ · rest %@"),
                            Cycle.time(Double(plan.sessionMinutes * 60)), Cycle.time(Double(plan.restMinutes * 60))))
                    .monospacedDigit()
            } else if plan.mode == .custom {
                Text(Cycle.time(Double(setup.customMinutes * 60))).monospacedDigit()
            }
            if setup.program.usesMusic {
                Text(setup.musicSource == .preset ? setup.musicPreset.label : model.t("Current library selection"))
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button(model.t("Apply setup")) { model.applyEarphoneSetup(); onApply() }
                Spacer()
                Button(model.t("Edit profile")) { edit(profile) }
                Button(role: .destructive) { deleting = profile } label: {
                    Label(model.t("Delete"), systemImage: "trash")
                }.labelStyle(.iconOnly).help(model.t("Delete"))
            }.disabled(!model.canChangeEarphones)
        }
    }

    private func edit(_ profile: EarphoneProfile?) {
        editingID = profile?.id
        name = profile?.name ?? ""
        minutes = profile?.targetMinutes ?? PlaybackPlan.targetMinutes
        gainPresetID = profile?.gainPresetID
        saveCurrentGain = false
        presetName = ""
        capture = profile == nil
        issue = nil
        editing = true
    }

    private var gainEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $saveCurrentGain) {
                Text(model.t("Save current gain as a new preset") + " · " + GainPolicy.display(model.settings.gainDB))
                    .monospacedDigit()
            }
            .disabled(!saveCurrentGain && model.gainControlsDisabled)
            if saveCurrentGain {
                let base = name.trimmingCharacters(in: .whitespacesAndNewlines)
                let suggested = base.isEmpty ? model.t("Use earphone name") : model.gainPresetLibrary.availableName(forEarphone: base)
                LabeledContent(model.t("Preset name")) {
                    TextField(model.t("Preset name"), text: $presetName, prompt: Text(verbatim: suggested))
                        .labelsHidden()
                }
                if let output = model.device {
                    Label { Text(verbatim: output.name) } icon: { Image(systemName: "speaker.wave.2") }
                        .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        .help(output.name)
                }
            } else if !model.gainPresetLibrary.presets.isEmpty || gainPresetID != nil {
                Picker(model.t("Gain preset"), selection: $gainPresetID) {
                    Text(model.t("No gain preset")).tag(String?.none)
                    ForEach(model.gainPresetLibrary.presets) { preset in
                        Text(preset.name + " · " + GainPolicy.display(preset.gainDB)).tag(Optional(preset.id))
                    }
                    if let gainPresetID, !model.gainPresetLibrary.presets.contains(where: { $0.id == gainPresetID }) {
                        Text(model.t("Missing preset")).tag(Optional(gainPresetID))
                    }
                }
                if gainPresetID != nil {
                    Text(model.t("Linked gain help")).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if model.device == nil {
                Text(model.t("Select an output device first."))
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(model.t("Earphone name"), text: $name)
            Text(model.t("Signal time target")).font(.headline)
            DurationFields(minutes: $minutes, hoursLabel: model.t("Hours"), minutesLabel: model.t("Minutes"))
            gainEditor
                .onChange(of: saveCurrentGain) { _, _ in issue = nil }
                .onChange(of: presetName) { _, _ in issue = nil }
            if editingID != nil {
                Toggle(model.t("Replace saved setup with current settings"), isOn: $capture)
            }
            if capture {
                Text(model.t("Earphone setup help")).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let issue { Label(issue, systemImage: "exclamationmark.triangle").fixedSize(horizontal: false, vertical: true) }
            HStack {
                Button(model.t("Cancel")) { editing = false }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(model.t("Save")) {
                    do {
                        let gain: EarphoneGainChoice = saveCurrentGain ? .saveCurrent(name: presetName) : .link(gainPresetID)
                        pending = try model.saveEarphone(id: editingID, name: name, targetMinutes: minutes,
                                                         captureSetup: capture, gain: gain)
                        editing = false
                    } catch { issue = model.t(error.localizedDescription) }
                }.disabled(!model.canChangeEarphones || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                           || minutes < 1 || (saveCurrentGain && model.gainControlsDisabled))
            }
        }
    }
}
