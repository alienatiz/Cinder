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
    private enum GainMode { case link, overwrite, create }
    private enum EditorState: Equatable {
        case closed, editing(EarphoneProfile?), invalidated
    }

    @ObservedObject var model: AppModel
    var onApply: () -> Void = {}
    @State private var editorState = EditorState.closed
    @State private var editingID: UUID?
    @State private var deleting: EarphoneProfile?
    @State private var name = ""
    @State private var minutes = PlaybackPlan.targetMinutes
    @State private var capture = false
    @State private var limitsGain = false
    @State private var gainLimit = -30
    @State private var gainPresetID: String?
    @State private var gainMode: GainMode = .link
    @State private var originalPreset: GainPreset?
    @State private var pendingOverwrite: EarphoneGainOverwrite?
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
                if editorState == .closed {
                    Button { edit(nil) } label: {
                        Label(model.t("Add profile"), systemImage: "plus")
                    }.disabled(!model.canChangeEarphones)
                }
            }
            if editorState == .invalidated {
                Label(model.t("Earphone profile changed"), systemImage: "arrow.triangle.2.circlepath")
                    .fixedSize(horizontal: false, vertical: true)
                Button(model.t("Cancel")) { editorState = .closed }.keyboardShortcut(.cancelAction)
            } else if editorState != .closed {
                editor
            } else {
                if !model.earphones.profiles.isEmpty {
                    EarphonePicker(model: model, pending: $pending).labelsHidden()
                }
                if let profile = model.activeEarphone {
                    progress(profile)
                    if let result = profile.lastCheck {
                        HStack {
                            Label(model.t(result.verdict.label), systemImage: "ear")
                            Spacer()
                            Text(model.sessionDate(result.date)).foregroundStyle(.secondary)
                        }.font(.callout)
                        if !result.note.isEmpty {
                            Text(verbatim: result.note).lineLimit(2).help(result.note).textSelection(.enabled)
                        }
                    }
                    if let limit = profile.maximumGainDB {
                        LabeledContent(model.t("Maximum app gain"), value: GainPolicy.display(limit)).monospacedDigit()
                    }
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
            if !enabled { editorState = .closed; deleting = nil; pendingOverwrite = nil }
        }
        .onReceive(model.$sessionHistory) { history in
            let selected = history.earphones?.selected
            if let deleting, deleting != selected { self.deleting = nil }
            // Switching back can leave the other profile's gain in effect.
            if case .editing(let original) = editorState, original != selected {
                editorState = .invalidated
                pendingOverwrite = nil
            }
        }
        .modifier(GainPresetPrompt(model: model, pending: $pending))
        .alert(model.t("Delete earphone profile?"), isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { profile in
            Button(model.t("Delete"), role: .destructive) {
                if profile == model.activeEarphone { model.deleteEarphone(profile.id) }
            }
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
                .tint(Color.playbackAccent(theme, scheme))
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
            Text(model.t(setup.program.label))
                .help(model.t(plan.mode.label)).accessibilityHint(Text(model.t(plan.mode.label)))
            if plan.mode == .split40 {
                Text(String(format: model.t("Play %@, rest %@"),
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
        limitsGain = profile?.maximumGainDB != nil
        gainLimit = Int(floor(profile?.maximumGainDB ?? min(model.settings.gainDB, GainPolicy.initial)))
        gainPresetID = profile?.gainPresetID
        originalPreset = model.gainPresetLibrary.presets.first { $0.id == profile?.gainPresetID }
        gainMode = .link
        pendingOverwrite = nil
        presetName = ""
        capture = profile == nil
        issue = nil
        editorState = .editing(model.activeEarphone)
    }

    private var overwrite: EarphoneGainOverwrite? {
        guard let review = model.gainOverwrite(for: editingID), review.original == originalPreset else { return nil }
        return review
    }

    private var gainEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            if originalPreset != nil {
                Picker(model.t("Gain preset"), selection: $gainMode) {
                    Text(model.t("Choose preset")).tag(GainMode.link)
                    Text(model.t("Overwrite")).tag(GainMode.overwrite)
                    Text(model.t("Save as new")).tag(GainMode.create)
                }.pickerStyle(.segmented).labelsHidden()
            } else {
                Toggle(isOn: Binding(get: { gainMode == .create }, set: { gainMode = $0 ? .create : .link })) {
                    Text(model.t("Save current gain as a new preset") + " " + GainPolicy.display(model.settings.gainDB))
                        .monospacedDigit()
                }
                .disabled(gainMode != .create && model.gainControlsDisabled)
            }
            switch gainMode {
            case .overwrite:
                if let review = overwrite {
                    HStack {
                        Text(review.original.name).lineLimit(1).truncationMode(.middle).help(review.original.name)
                        Spacer()
                        Text(GainPolicy.display(review.original.gainDB) + " → " + GainPolicy.display(review.replacement.gainDB))
                            .monospacedDigit().fixedSize()
                    }
                    if !review.otherProfileIDs.isEmpty {
                        Label(model.t("Shared gain preset warning"), systemImage: "person.2")
                            .font(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                } else if model.device != nil {
                    Text(model.t("Review the gain preset again.")).font(.callout)
                }
            case .create:
                let base = name.trimmingCharacters(in: .whitespacesAndNewlines)
                let suggested = base.isEmpty ? model.t("Use earphone name") : model.gainPresetLibrary.availableName(forEarphone: base)
                LabeledContent(model.t("Preset name")) {
                    TextField(model.t("Preset name"), text: $presetName, prompt: Text(verbatim: suggested))
                        .labelsHidden()
                }
            case .link:
                if !model.gainPresetLibrary.presets.isEmpty || gainPresetID != nil {
                    presetPicker
                }
            }
            if model.device == nil {
                Text(model.t("Select an output device first."))
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            } else if gainMode != .link, let output = model.device {
                HStack {
                    Label { Text(verbatim: output.name) } icon: { Image(systemName: "speaker.wave.2") }
                        .lineLimit(1).truncationMode(.middle).help(output.name)
                    if originalPreset != nil && gainMode == .create {
                        Text(GainPolicy.display(model.settings.gainDB)).monospacedDigit().fixedSize()
                    }
                }.font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var presetPicker: some View {
        Picker(model.t("Gain preset"), selection: $gainPresetID) {
            Text(model.t("No gain preset")).tag(String?.none)
            ForEach(model.gainPresetLibrary.presets) { preset in
                Text(preset.name + " (" + GainPolicy.display(preset.gainDB) + ")").tag(Optional(preset.id))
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

    private func save(_ gain: EarphoneGainChoice) {
        guard editorState == .editing(model.activeEarphone) else { return }
        do {
            pending = try model.saveEarphone(id: editingID, name: name, targetMinutes: minutes,
                                             captureSetup: capture, gain: gain,
                                             maximumGainDB: limitsGain ? Double(gainLimit) : nil)
            editorState = .closed
        } catch { issue = model.t(error.localizedDescription) }
    }

    private func saveProfile() {
        switch gainMode {
        case .link: save(.link(gainPresetID))
        case .create: save(.saveCurrent(name: presetName))
        case .overwrite:
            guard let review = overwrite else { return }
            if review.needsConfirmation { pendingOverwrite = review }
            else { save(.overwrite(review)) }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(model.t("Earphone name"), text: $name)
            Text(model.t("Signal time target")).font(.headline)
            DurationFields(minutes: $minutes, model: model)
            HStack(spacing: 8) {
                Toggle(model.t("Maximum app gain"), isOn: $limitsGain)
                Spacer()
                if limitsGain {
                    NumberControl(model: model, title: model.t("Maximum app gain"), value: $gainLimit,
                                  range: Int(GainPolicy.minimum)...Int(GainPolicy.maximum)) {
                        Text(GainPolicy.display(Double(gainLimit))).monospacedDigit().frame(minWidth: 56)
                    }
                }
                InfoHint(summary: model.t("Gain limit tooltip"), text: model.t("Gain limit help"))
            }
            gainEditor
                .onChange(of: gainMode) { _, _ in issue = nil }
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
                Button(model.t("Cancel")) { editorState = .closed }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(model.t(gainMode == .overwrite ? "Overwrite" : "Save"), action: saveProfile)
                    .disabled(!model.canChangeEarphones || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              || minutes < 1 || (gainMode != .link && model.gainControlsDisabled)
                              || (gainMode == .overwrite && overwrite == nil))
            }
        }
        .alert(model.t("Overwrite the linked preset?"), isPresented: Binding(
            get: { pendingOverwrite != nil }, set: { if !$0 { pendingOverwrite = nil } }
        ), presenting: pendingOverwrite) { review in
            Button(model.t("Cancel"), role: .cancel) { }.keyboardShortcut(.defaultAction)
            Button(model.t("Overwrite"), role: .destructive) { save(.overwrite(review)) }
        } message: { review in
            Text(verbatim: model.overwriteMessage(for: review))
        }
    }
}

extension AppModel {
    func linkedProfileNames(_ links: [GainPresetLink]) -> String {
        let names = links.prefix(3).map(\.name).joined(separator: ", ")
        return links.count > 3 ? "\(names) … (+\(links.count - 3))" : names
    }

    func overwriteMessage(for review: EarphoneGainOverwrite) -> String {
        let original = review.original
        let updated = review.replacement
        var lines = [original.name + " " + GainPolicy.display(original.gainDB) + " → " + GainPolicy.display(updated.gainDB)]
        if !review.otherProfileIDs.isEmpty {
            lines.append(t("Shared gain preset warning"))
            lines.append(linkedProfileNames(review.links))
        }
        if review.changesOutput {
            lines.append(t("Replace saved output warning"))
            lines.append(t("Saved output") + " " + (original.outputName ?? t("Unknown output")))
            lines.append(t("Current output") + " " + (updated.outputName ?? t("Unknown output")))
        }
        return lines.joined(separator: "\n")
    }
}
