import CinderCore
import Foundation

extension AppModel {
    var playbackStatus: String {
        if installingUpdate { return t("Updating Cinder…") }
        if musicTransport.active { return t("Music player") }
        if let seconds = outputCheckSeconds { return t("Output check") + String(format: " 0:%02d", seconds) }
        if planRun?.nextStart != nil { return t("Resting between sessions") }
        if armed != nil { return t("Waiting for scheduled start — no sound") }
        if state == .idle && device == nil { return t("Select an output device first.") }
        if state == .completed, planRun?.phase == .cancelled { return t("idle") }
        return t(state.rawValue)
    }
    var playbackSymbol: String {
        if musicTransport.active { return musicTransport.phase == .paused ? "pause.fill" : "music.note" }
        if checkingOutput { return "speaker.wave.2.fill" }
        if armed != nil { return "clock" }
        if state == .idle && device == nil { return "speaker.slash" }
        switch state {
        case .playing: return "waveform"
        case .paused, .pausing: return "pause.fill"
        case .failed: return "exclamationmark.triangle"
        case .completed: return planRun?.phase == .cancelled ? "flame.fill" : "checkmark.circle"
        default: return "flame.fill"
        }
    }

    /// When a session owns the controls, its status takes the place of setup guidance.
    var startIssue: String? {
        if libraryBusy { return t("Checking music…") }
        guard !isLocked else { return nil }
        guard device != nil else { return t("Select an output device first.") }
        return musicProblem
    }

    var canStart: Bool { !isLocked && startIssue == nil }
    var canTogglePause: Bool { state == .playing || state == .paused }
    var canStop: Bool { musicTransport.active || checkingOutput || ((state.locksSettings || armed != nil) && state != .stopping) }

    var primaryPlaybackTitle: String {
        if musicTransport.active { return musicTransport.phase == .paused ? "Resume" : "Pause" }
        switch state {
        case .playing: return "Pause"
        case .paused: return "Resume"
        default: return "Start"
        }
    }

    var canPerformPrimaryPlaybackAction: Bool {
        musicTransport.active ? musicTransport.canPlay : canTogglePause || canStart
    }

    /// The playback menu and its keyboard shortcut use the same guarded action.
    func performPrimaryPlaybackAction() {
        if musicTransport.active {
            musicTransport.toggle()
        } else if canTogglePause {
            togglePause()
        } else if canStart {
            start()
        }
    }
}
