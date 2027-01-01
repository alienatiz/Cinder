import Foundation
import CinderCore

enum EarphoneGainChoice {
    case link(String?)
    case saveCurrent(name: String)
    case overwrite(EarphoneGainOverwrite)
}

struct GainPresetLink: Equatable {
    let id: UUID
    let name: String
}

/// The exact preset, output and other links shown before an overwrite.
struct EarphoneGainOverwrite: Equatable {
    let profileID: UUID?
    let original: GainPreset
    let replacement: GainPreset
    let links: [GainPresetLink]

    var otherProfileIDs: [UUID] { links.compactMap { $0.id == profileID ? nil : $0.id } }
    var changesOutput: Bool { original.outputUID != replacement.outputUID }
    var needsConfirmation: Bool { changesOutput || !otherProfileIDs.isEmpty }
}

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
              min(preset.gainDB, maximumAppGain) != settings.gainDB, (try? preset.validate()) != nil else { return nil }
        return GainPresetConfirmation(preset: preset, output: output, currentGain: settings.gainDB, earphone: profile)
    }

    func gainOverwrite(for id: UUID?) -> EarphoneGainOverwrite? {
        guard canChangeEarphones, let id,
              id == activeEarphone?.id, let preset = linkedGainPreset else { return nil }
        return gainOverwrite(replacing: preset)
    }

    func gainPresetLinks(_ id: String) -> [GainPresetLink] {
        earphones.profiles.compactMap {
            $0.gainPresetID == id ? GainPresetLink(id: $0.id, name: $0.name) : nil
        }
    }

    func gainOverwrite(replacing preset: GainPreset) -> EarphoneGainOverwrite? {
        guard historyWritable, !gainControlsDisabled, let output = device else { return nil }
        let id = activeEarphone?.id
        let updated = GainPreset(id: preset.id, name: preset.name, gainDB: settings.gainDB,
                                 outputUID: output.uid, outputName: output.name)
        return EarphoneGainOverwrite(profileID: id, original: preset, replacement: updated,
                                      links: gainPresetLinks(preset.id))
    }

    func changeEarphones(saving presets: GainPresetLibrary? = nil, waitForSave: Bool = false,
                         _ edit: (inout EarphoneLibrary) throws -> Void) throws {
        guard canChangeEarphones else { throw CinderError.audio("Earphone profiles are unavailable right now.") }
        let previousID = earphones.selectedID
        let previousPresetID = activeEarphone?.gainPresetID
        var library = earphones
        try edit(&library)
        try library.validate()
        if let presets {
            var history = sessionHistory
            history.earphones = library
            try historyWriter.save(history, replacing: gainPresetLibrary, with: presets)
            gainPresetLibrary = presets
            sessionHistory = history
            historyError = nil
        } else if waitForSave {
            var history = sessionHistory
            history.earphones = library
            try historyWriter.saveAndWait(history)
            sessionHistory = history
            historyError = nil
        } else {
            sessionHistory.earphones = library
            saveSessionHistory()
        }
        // The Output picker also determines which preset Update and Delete act on.
        if previousID != library.selectedID || previousPresetID != library.selected?.gainPresetID {
            gainPresetSelection = ""
        }
        if goalSelected {
            if activeEarphone == nil { goalSelected = false }
            resetProgressForConfiguration()
        }
        if playerLoaded && previousID != library.selectedID {
            musicTransport.setGain(min(GainPolicy.initial, settings.gainDB, musicTransport.gain))
        }
        enforceEarphoneGain()
        widgetPublisher?.changed(self)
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
                      gain: EarphoneGainChoice = .link(nil), maximumGainDB: Double? = nil) throws -> GainPresetConfirmation? {
        let previous = activeEarphone
        var profile: EarphoneProfile
        if let id {
            guard let existing = previous, existing.id == id else {
                throw CinderError.audio("Earphone profile changed")
            }
            profile = existing
        } else {
            profile = EarphoneProfile(name: name, targetMinutes: targetMinutes, settings: settings)
        }
        profile.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.targetMinutes = targetMinutes
        profile.maximumGainDB = maximumGainDB
        var updatedPresets: GainPresetLibrary?
        switch gain {
        case .link(let presetID):
            if let presetID, presetID != profile.gainPresetID,
               !gainPresetLibrary.presets.contains(where: { $0.id == presetID }) {
                throw CinderError.audio("Linked gain preset unavailable")
            }
            profile.gainPresetID = presetID
        case .saveCurrent(let name):
            guard let output = device else { throw CinderError.noDevice }
            let customName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let presetName = customName.isEmpty ? gainPresetLibrary.availableName(forEarphone: profile.name) : customName
            let preset = GainPreset(name: presetName, gainDB: settings.gainDB,
                                    outputUID: output.uid, outputName: output.name)
            updatedPresets = try gainPresetLibrary.adding(preset)
            profile.gainPresetID = preset.id
        case .overwrite(let review):
            guard gainOverwrite(for: id) == review else {
                throw CinderError.audio("Review the gain preset again.")
            }
            var presets = gainPresetLibrary
            try presets.upsert(review.replacement)
            updatedPresets = presets
        }
        if captureSetup { profile.setup = EarphoneSetup(settings) }
        try changeEarphones(saving: updatedPresets) { try $0.save(profile) }
        if updatedPresets != nil { gainPresetSelection = profile.gainPresetID ?? "" }
        guard previous?.id != profile.id || previous?.gainPresetID != profile.gainPresetID else { return nil }
        return earphoneGainConfirmation
    }

    func saveCheckResult(_ result: EarphoneCheckResult, for id: UUID) throws {
        guard var profile = activeEarphone, profile.id == id, canChangeEarphones else {
            throw CinderError.audio("Earphone profiles are unavailable right now.")
        }
        profile.lastCheck = result
        var library = earphones
        try library.save(profile)
        sessionHistory.earphones = library
        saveSessionHistory()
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
            goalSelected = false
            settings = proposed
            resetProgressForConfiguration()
            savePlanPreference()
            saveMusicPreference()
            tab = 0
        } catch { self.error = t(error.localizedDescription) }
    }
}
