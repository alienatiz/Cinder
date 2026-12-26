import SwiftUI
import CinderCore

@MainActor struct GainPresetView: View {
    @ObservedObject var model: AppModel
    @State private var naming = false
    @State private var name = ""
    var body: some View {
        Panel(title: model.t("Gain Presets"), compact: true) {
            HStack(spacing: 10) {
                if model.gainPresetLibrary.presets.isEmpty {
                    Text(model.t("App gain") + " · " + GainPolicy.display(model.settings.gainDB)).monospacedDigit()
                } else {
                    Picker(model.t("Earphones"), selection: $model.gainPresetSelection) {
                        Text(model.t("Select preset")).tag("")
                        ForEach(model.gainPresetLibrary.presets) { preset in
                            Text(preset.name + " · " + GainPolicy.display(preset.gainDB)).tag(preset.id)
                        }
                    }
                    .labelsHidden().disabled(model.gainControlsDisabled)
                    Button(model.t("Apply"), action: model.applyGainPreset)
                        .disabled(model.gainControlsDisabled || model.selectedGainPreset == nil)
                }
                Spacer(minLength: 0)
                Button { name = ""; naming = true } label: {
                    Label(model.t("Save gain preset"), systemImage: "plus")
                }.fixedSize().disabled(model.gainControlsDisabled)
                    .popover(isPresented: $naming) { nameEditor }
                InfoHint(text: model.t("Gain preset help"))
            }
            if let preset = model.selectedGainPreset {
                HStack(spacing: 10) {
                    Text(model.t("Preset") + " · " + GainPolicy.display(preset.gainDB))
                        .monospacedDigit().help(preset.name)
                    Spacer()
                    Button(model.t("Update")) {
                        model.saveGainPreset(name: preset.name, replacing: preset.id)
                    }
                    Button(model.t("Delete"), role: .destructive, action: model.deleteGainPreset)
                }.disabled(model.gainControlsDisabled)
                if let uid = preset.outputUID, uid != model.selectedUID {
                    Label(model.t("Saved with a different output. Check the volume before applying.") + " · " + (preset.outputName ?? ""), systemImage: "exclamationmark.triangle")
                        .font(.callout).lineLimit(2)
                }
            }
        }.onChange(of: model.gainControlsDisabled) { _, disabled in if disabled { naming = false } }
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
