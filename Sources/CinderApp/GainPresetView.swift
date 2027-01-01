import SwiftUI
import CinderCore

@MainActor struct GainPresetView: View {
    @ObservedObject var model: AppModel
    @State private var naming = false
    @State private var name = ""
    @State private var pending: GainPresetConfirmation?
    @State private var overwrite: EarphoneGainOverwrite?
    @State private var deletion: GainPresetDeletion?
    var body: some View {
        Panel(title: model.t("Gain Presets"), compact: true) {
            HStack(spacing: 10) {
                if model.gainPresetLibrary.presets.isEmpty {
                    Text(model.t("App gain") + " " + GainPolicy.display(model.settings.gainDB)).monospacedDigit()
                } else {
                    Picker(model.t("Gain Presets"), selection: $model.gainPresetSelection) {
                        Text(model.t("Select preset")).tag("")
                        ForEach(model.gainPresetLibrary.presets) { preset in
                            Text(preset.name + " (" + GainPolicy.display(preset.gainDB) + ")").tag(preset.id)
                        }
                    }
                    .labelsHidden().disabled(model.gainControlsDisabled)
                    Button(model.t("Apply")) { pending = model.applyGainPreset() }
                        .disabled(model.gainControlsDisabled || model.selectedGainPreset == nil)
                }
                Spacer(minLength: 0)
                Button { name = ""; naming = true } label: {
                    Label(model.t("Save gain preset"), systemImage: "plus")
                }.fixedSize().disabled(model.gainControlsDisabled)
                    .popover(isPresented: $naming) { nameEditor }
                InfoHint(summary: model.t("Gain preset tooltip"), text: model.t("Gain preset help"))
            }
            if let preset = model.selectedGainPreset {
                HStack(spacing: 10) {
                    let savedName = preset.outputName ?? model.t("Unknown output")
                    Text(model.t("Saved output") + " " + savedName)
                        .lineLimit(1).truncationMode(.middle).help(savedName)
                    Spacer()
                    Button(model.t("Update")) {
                        guard let review = model.outputGainOverwrite, review.original == preset else { return }
                        if review.needsConfirmation { overwrite = review }
                        else { model.saveGainPreset(name: preset.name, replacing: preset.id) }
                    }
                    .disabled(!model.historyWritable)
                    Button(model.t("Delete"), role: .destructive) {
                        guard let review = model.gainPresetDeletion, review.preset == preset else { return }
                        if review.links.isEmpty { model.deleteGainPreset(review) }
                        else { deletion = review }
                    }
                    .disabled(model.gainPresetDeletion == nil)
                }.disabled(model.gainControlsDisabled)
                if let review = model.gainPresetConfirmation {
                    Label(model.outputWarning(for: review), systemImage: "exclamationmark.triangle")
                        .font(.callout).lineLimit(2)
                }
            }
        }
        .onChange(of: model.gainControlsDisabled) { _, disabled in if disabled { naming = false } }
        .onChange(of: overwrite.map { $0 == model.outputGainOverwrite }) { _, valid in
            if valid == false { overwrite = nil }
        }
        .alert(model.t("Overwrite the linked preset?"), isPresented: Binding(
            get: { overwrite != nil }, set: { if !$0 { overwrite = nil } }
        ), presenting: overwrite) { review in
            Button(model.t("Cancel"), role: .cancel) { }.keyboardShortcut(.defaultAction)
            Button(model.t("Overwrite"), role: .destructive) {
                model.saveGainPreset(name: review.original.name, replacing: review.original.id, confirming: review)
            }
        } message: { review in
            Text(verbatim: model.overwriteMessage(for: review))
        }
        .onChange(of: deletion.map { $0 == model.gainPresetDeletion }) { _, valid in
            if valid == false { deletion = nil }
        }
        .alert(model.t("Delete linked gain preset?"), isPresented: Binding(
            get: { deletion != nil }, set: { if !$0 { deletion = nil } }
        ), presenting: deletion) { review in
            Button(model.t("Cancel"), role: .cancel) { }.keyboardShortcut(.defaultAction)
            Button(model.t("Delete"), role: .destructive) { model.deleteGainPreset(review) }
        } message: { review in
            Text(verbatim: [review.preset.name, model.linkedProfileNames(review.links),
                            model.t("Delete linked gain preset help")].joined(separator: "\n"))
        }
        .modifier(GainPresetPrompt(model: model, pending: $pending))
    }

    private var nameEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.t("Save gain preset")).font(.headline)
            TextField(model.t("Preset name"), text: $name)
            Text(GainPolicy.display(model.settings.gainDB)).monospacedDigit()
            Text(model.device?.name ?? "").foregroundStyle(.secondary)
            HStack {
                Button(model.t("Cancel")) { naming = false }
                Spacer()
                Button(model.t("Save")) {
                    if model.saveGainPreset(name: name) { naming = false }
                }.disabled(model.gainControlsDisabled || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(20).frame(width: 340)
    }
}

struct GainPresetPrompt: ViewModifier {
    @ObservedObject var model: AppModel
    @Binding var pending: GainPresetConfirmation?

    func body(content: Content) -> some View {
        let linked = pending?.earphone != nil
        content
            .onChange(of: pending.map { model.isCurrentGainReview($0) }) { _, valid in
                if valid == false { pending = nil }
            }
            .alert(model.t(linked ? "Apply linked gain preset?" : "Apply this gain to the current output?"),
                   isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                   presenting: pending) { review in
                Button(model.t(linked ? "Keep current gain" : "Cancel"), role: .cancel) { }
                    .keyboardShortcut(.defaultAction)
                Button(model.t(linked ? "Apply gain" : "Apply")) { model.confirmGainPreset(review) }
            } message: { review in
                Text(verbatim: model.gainConfirmationMessage(for: review))
            }
    }
}

extension AppModel {
    fileprivate func outputWarning(for review: GainPresetConfirmation) -> String {
        if (review.preset.outputUID ?? "").isEmpty {
            return t("The original output is unknown. Check the volume before applying.")
        }
        return t("Saved with a different output. Check the volume before applying.")
    }

    func gainConfirmationMessage(for review: GainPresetConfirmation) -> String {
        var lines: [String] = []
        let differentOutput = review.preset.outputUID != review.output.uid
        if differentOutput { lines += [outputWarning(for: review), ""] }
        if let profile = review.earphone { lines.append(t("Earphone profile") + " " + profile.name) }
        lines.append(t("Preset") + " " + review.preset.name)
        if differentOutput {
            let saved = review.preset.outputName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            lines.append(t("Saved output") + " " + (saved.isEmpty ? t("Unknown output") : saved))
        }
        lines.append(t("Current output") + " " + review.output.name)
        if review.preset.gainDB > maximumAppGain {
            lines.append(t("Maximum app gain") + " " + GainPolicy.display(maximumAppGain))
        }
        let gain = GainPolicy.display(review.currentGain) + " → " + GainPolicy.display(min(review.preset.gainDB, maximumAppGain))
        lines.append(t("App gain") + " " + gain)
        return lines.joined(separator: "\n")
    }
}
