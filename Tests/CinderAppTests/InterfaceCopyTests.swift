import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp

final class InterfaceCopyTests: XCTestCase {
    @MainActor func testShortLabelsKeepPreciseDetailsAndPreserveCustomNames() {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.settings.playbackPlan = PlaybackPlan(mode: .split40, sessionMinutes: 180, restMinutes: 30)
        let custom = SchedulingPreset(name: "My own name", time: "02:00", repeatDays: 0, sessions: 1)
        for language in ["ko", "en", "ja"] {
            model.language = language
            XCTAssertEqual(model.schedulingTitle(custom), custom.name)
            XCTAssertTrue(model.planSummary.contains("14"))
            XCTAssertFalse(model.planSummary.contains("01:00:00"))
            XCTAssertTrue(model.planDetail.contains("01:00:00"))
            XCTAssertTrue(model.t("Shortcut list").contains("⌘5"))
            for item in [model.planSummary, model.planDetail, model.playlistSummary,
                         model.t("Keyboard shortcuts"), model.t("Development"), model.t("Stable")]
                + OutputCheck.allCases.map({ model.t($0.label) }) {
                XCTAssertFalse(item.contains("\u{00B7}"))
            }
        }
    }
}
