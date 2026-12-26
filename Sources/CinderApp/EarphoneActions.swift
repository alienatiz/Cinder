import Foundation
import CinderCore

extension AppModel {
    var earphones: EarphoneLibrary { sessionHistory.earphones ?? EarphoneLibrary() }
    var activeEarphone: EarphoneProfile? { earphones.selected }
    var canChangeEarphones: Bool { historyWritable && !isLocked && sessionRecorder == nil }

    private func changeEarphones(_ edit: (inout EarphoneLibrary) throws -> Void) throws {
        guard canChangeEarphones else { throw CinderError.audio("Earphone profiles are unavailable right now.") }
        var library = earphones
        try edit(&library)
        try library.validate()
        sessionHistory.earphones = library
        saveSessionHistory()
    }

    func selectEarphone(_ id: UUID?) {
        guard canChangeEarphones, id != earphones.selectedID else { return }
        do { try changeEarphones { $0.selectedID = id } }
        catch { self.error = t(error.localizedDescription) }
    }

    func saveEarphone(id: UUID?, name: String, targetMinutes: Int, captureSetup: Bool) throws {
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
        if captureSetup { profile.setup = EarphoneSetup(settings) }
        try changeEarphones { try $0.save(profile) }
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
