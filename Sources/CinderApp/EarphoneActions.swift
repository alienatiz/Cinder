import Foundation
import CinderCore

extension AppModel {
    var earphones: EarphoneLibrary { sessionHistory.earphones ?? EarphoneLibrary() }
    var activeEarphone: EarphoneProfile? { earphones.selected }
    var linkedGainPreset: GainPreset? {
        guard let id = activeEarphone?.gainPresetID else { return nil }
        return gainPresetLibrary.presets.first { $0.id == id }
    }
    var canChangeEarphones: Bool { historyWritable && !isLocked && sessionRecorder == nil }

    // A different pair of earphones can share the same DAC and output UID.
    var earphoneGainConfirmation: GainPresetConfirmation? {
        guard canChangeEarphones, !gainControlsDisabled, let output = device,
              let profile = activeEarphone, let preset = linkedGainPreset,
              preset.gainDB != settings.gainDB, (try? preset.validate()) != nil else { return nil }
        return GainPresetConfirmation(preset: preset, output: output, currentGain: settings.gainDB, earphone: profile)
    }

    private func changeEarphones(_ edit: (inout EarphoneLibrary) throws -> Void) throws {
        guard canChangeEarphones else { throw CinderError.audio("Earphone profiles are unavailable right now.") }
        var library = earphones
        try edit(&library)
        try library.validate()
        sessionHistory.earphones = library
        saveSessionHistory()
    }

    @discardableResult
    func selectEarphone(_ id: UUID?) -> GainPresetConfirmation? {
        guard canChangeEarphones, id != earphones.selectedID else { return nil }
        do { try changeEarphones { $0.selectedID = id } }
        catch { self.error = t(error.localizedDescription); return nil }
        return earphoneGainConfirmation
    }

    @discardableResult
    func saveEarphone(id: UUID?, name: String, targetMinutes: Int, captureSetup: Bool,
                      gainPresetID: String? = nil) throws -> GainPresetConfirmation? {
        let previous = activeEarphone
        var profile: EarphoneProfile
        if let id {
            guard let existing = earphones.profiles.first(where: { $0.id == id }) else {
                throw CinderError.audio("Earphone profiles are unavailable right now.")
            }
            profile = existing
        } else {
            profile = EarphoneProfile(name: name, targetMinutes: targetMinutes, settings: settings)
        }
        profile.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.targetMinutes = targetMinutes
        if let gainPresetID, gainPresetID != profile.gainPresetID,
           !gainPresetLibrary.presets.contains(where: { $0.id == gainPresetID }) {
            throw CinderError.audio("Linked gain preset unavailable")
        }
        profile.gainPresetID = gainPresetID
        if captureSetup { profile.setup = EarphoneSetup(settings) }
        try changeEarphones { try $0.save(profile) }
        guard previous?.id != profile.id || previous?.gainPresetID != gainPresetID else { return nil }
        return earphoneGainConfirmation
    }

    func deleteEarphone(_ id: UUID) {
        guard canChangeEarphones else { return }
        do { try changeEarphones { $0.remove(id) } }
        catch { self.error = t(error.localizedDescription) }
    }

    func applyEarphoneSetup() {
        guard canChangeEarphones, let profile = activeEarphone else { return }
        do {
            var proposed = settings
            try profile.setup.apply(to: &proposed)
            try proposed.validatePlayback()
            settings = proposed
            resetProgressForConfiguration()
            savePlanPreference()
            saveMusicPreference()
            tab = 0
        } catch { self.error = t(error.localizedDescription) }
    }
}
