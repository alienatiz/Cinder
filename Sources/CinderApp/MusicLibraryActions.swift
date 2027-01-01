import Foundation
import CinderCore
import CinderStorage

extension AppModel {
    func selectMusicSource(_ source: MusicSource) {
        guard !isLocked else { return }
        settings.musicSource = source
        resetProgressForConfiguration(); saveMusicPreference()
    }
    func selectPresetMusic(_ preset: PresetMusic) {
        guard !isLocked else { return }
        settings.musicPreset = preset
        resetProgressForConfiguration(); saveMusicPreference()
    }
    func useMusicProgram() {
        guard !isLocked else { return }
        settings.program = .music; resetProgressForConfiguration(); tab = 0
    }
    func saveMusicPreference() {
        if let sessionSettingsIssue { error = sessionSettingsIssue; return }
        do { try storage.saveMusicPreference(source: settings.selectedMusicSource, preset: settings.selectedMusicPreset) }
        catch { self.error = t(error.localizedDescription) }
    }
    var musicSummary: String {
        if settings.selectedMusicSource == .preset {
            return settings.selectedMusicPreset.label
        }
        if selectedMusic.isEmpty {
            return t(settings.selectedProgram == .music ? "Choose tracks or Preset Music in Music." : "No tracks selected: step 4 uses pink noise.")
        }
        return playlistSummary
    }
    var playlistSummary: String {
        String(format: t("Tracks %d"), selectedMusic.count) + "  " + Cycle.time(musicSeconds)
    }
    func selectMusic(_ path: String, included: Bool) {
        guard !isLocked, music.contains(path) else { return }
        if included {
            guard musicInspection.contains(where: { $0.path == path && $0.issue == nil }) else { return }
            selectedMusic.insert(path)
        } else { selectedMusic.remove(path) }
        saveMusicLibrary()
    }
    func selectPlayableMusic() {
        guard !isLocked else { return }
        selectedMusic = Set(musicInspection.lazy.filter { $0.issue == nil }.map(\.path))
        saveMusicLibrary()
    }
    func moveMusic(_ path: String, offset: Int) {
        guard !isLocked else { return }
        let indices = music.indices.filter { selectedMusic.contains(music[$0]) }
        guard let index = indices.firstIndex(where: { music[$0] == path }),
              indices.indices.contains(index + offset) else { return }
        let a = indices[index], b = indices[index + offset]
        guard musicInspection.indices.contains(max(a, b)) else { return }
        music.swapAt(a, b)
        musicInspection.swapAt(a, b)
        saveMusicLibrary()
    }
    func saveMusicLibrary() {
        do {
            let value = MusicPlaylist(paths: music, selected: selectedMusic)
            try value.validate()
            try Documents.write(value, to: storage.directory.appendingPathComponent("swift-music-library-v1.json"))
        } catch { self.error = error.localizedDescription }
    }
    func restoreMusicLibrary() {
        do {
            guard let value = try storage.savedPlaylist() else { return }
            replaceMusic(value.paths, selection: value.selected)
        } catch { self.error = error.localizedDescription }
    }
}

extension SettingsStore {
    func savedPlaylist() throws -> MusicPlaylist? {
        let url = directory.appendingPathComponent("swift-music-library-v1.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let playlist = try Documents.read(MusicPlaylist.self, at: url)
        try playlist.validate()
        return playlist
    }
}
