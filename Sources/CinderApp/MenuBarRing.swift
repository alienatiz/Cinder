import Foundation
import CinderCore

struct MenuBarRing: Equatable {
    let percent: Int
    let symbol: String

    @MainActor init?(model: AppModel, elapsed: Int) {
        guard model.menuBarDisplay == .ring, !model.checkingOutput, model.armed == nil,
              [.playing, .pausing, .paused].contains(model.state) else { return nil }
        let duration = max(1, Int(ceil(model.sessionDurationSeconds)))
        percent = min(duration, max(0, elapsed)) * 100 / duration
        let status = model.menuBarStatus(elapsed: elapsed)
        symbol = status.symbol == "waveform" ? "play" : status.symbol
    }
}
