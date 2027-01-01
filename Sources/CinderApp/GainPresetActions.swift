import Foundation
import CinderCore
import CinderPlatform
import CinderStorage

/// Capture exactly what the user reviews before changing a live output.
struct GainPresetConfirmation: Equatable {
    let preset: GainPreset
    let output: OutputDevice
    let currentGain: Double
    let earphone: EarphoneProfile?
}

struct GainPresetDeletion: Equatable {
    let preset: GainPreset
    let links: [GainPresetLink]
}

extension AppModel {
    var selectedGainPreset: GainPreset? { gainPresetLibrary.presets.first { $0.id == gainPresetSelection } }
    func loadGainPresets() {
        do { gainPresetLibrary = try GainPresetStore(directory: storage.directory).load() }
        catch { self.error = t(error.localizedDescription) }
    }
    var outputGainOverwrite: EarphoneGainOverwrite? {
        selectedGainPreset.flatMap { gainOverwrite(replacing: $0) }
    }
    @discardableResult func saveGainPreset(name: String, replacing id: String? = nil,
                                           confirming review: EarphoneGainOverwrite? = nil) -> Bool {
        guard !gainControlsDisabled else { return false }
        if let id {
            guard let original = gainPresetLibrary.presets.first(where: { $0.id == id }),
                  let current = gainOverwrite(replacing: original) else { return false }
            if let review {
                guard outputGainOverwrite == review, review == current, name == original.name else { return false }
            } else if current.needsConfirmation { return false }
        }
        do {
            var candidate = gainPresetLibrary
            let preset = GainPreset(id: id ?? UUID().uuidString, name: name, gainDB: settings.gainDB,
                                    outputUID: device?.uid, outputName: device?.name)
            try candidate.upsert(preset)
            let store = GainPresetStore(directory: storage.directory)
            guard try store.load() == gainPresetLibrary else { throw CinderError.audio("Gain presets changed on disk.") }
            try store.save(candidate)
            gainPresetLibrary = candidate; gainPresetSelection = preset.id
            return true
        } catch { self.error = t(error.localizedDescription); return false }
    }
    var gainPresetConfirmation: GainPresetConfirmation? {
        guard !gainControlsDisabled, let output = device, let preset = selectedGainPreset,
              preset.outputUID != output.uid else { return nil }
        return GainPresetConfirmation(preset: preset, output: output, currentGain: settings.gainDB, earphone: nil)
    }
    @discardableResult func applyGainPreset() -> GainPresetConfirmation? {
        guard !gainControlsDisabled, let preset = selectedGainPreset else { return nil }
        do { try preset.validate() } catch { self.error = t(error.localizedDescription); return nil }
        if let confirmation = gainPresetConfirmation { return confirmation }
        setGain(preset.gainDB)
        return nil
    }
    func isCurrentGainReview(_ confirmation: GainPresetConfirmation) -> Bool {
        let current = confirmation.earphone == nil ? gainPresetConfirmation : earphoneGainConfirmation
        return current == confirmation
    }
    func confirmGainPreset(_ confirmation: GainPresetConfirmation) {
        guard isCurrentGainReview(confirmation) else { return }
        if confirmation.earphone != nil { gainPresetSelection = confirmation.preset.id }
        setGain(confirmation.preset.gainDB)
    }
    var gainPresetDeletion: GainPresetDeletion? {
        guard historyWritable, !gainControlsDisabled, let preset = selectedGainPreset else { return nil }
        let links = gainPresetLinks(preset.id)
        guard links.isEmpty || canChangeEarphones else { return nil }
        return GainPresetDeletion(preset: preset, links: links)
    }

    func deleteGainPreset(_ review: GainPresetDeletion) {
        guard gainPresetDeletion == review else { return }
        do {
            var candidate = gainPresetLibrary
            candidate.presets.removeAll { $0.id == review.preset.id }
            if review.links.isEmpty {
                let store = GainPresetStore(directory: storage.directory)
                guard try store.load() == gainPresetLibrary else { throw CinderError.audio("Gain presets changed on disk.") }
                try store.save(candidate)
                gainPresetLibrary = candidate
            } else {
                try changeEarphones(saving: candidate) { $0.unlinkGainPreset(review.preset.id) }
            }
            gainPresetSelection = ""
        } catch { self.error = t(error.localizedDescription) }
    }
}
