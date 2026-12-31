import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp

final class InterfaceCopyTests: XCTestCase {
    @MainActor func testRequirementsDescribeTheInstalledArchitectureInEveryLanguage() {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        for (language, beta) in [("en", "Intel Beta"), ("ko", "Intel 베타"), ("ja", "Intel ベータ版")] {
            model.language = language
            XCTAssertEqual(model.localizedAppName("Cinder (Rosetta Test)"), "Cinder (Rosetta Test)")
            XCTAssertEqual(model.localizedAppName("Cinder"), "Cinder")
            XCTAssertEqual(model.localizedAppName("Cinder (Beta)"), language == "ko" ? "Cinder (개발판)" : "Cinder (Beta)")
            if language == "ko" {
                XCTAssertEqual(model.t("Beta"), "개발판")
                XCTAssertEqual(model.t("Stable"), "정식판")
                XCTAssertEqual(model.appDisplayName, Identity.name == "Cinder (Beta)" ? "Cinder (개발판)" : Identity.name)
                for key in ["Development tooltip", "Development help", "CLI preview notice"] {
                    XCTAssertTrue(model.t(key).contains("개발판"))
                }
            } else {
                XCTAssertEqual(model.appDisplayName, Identity.name)
            }
            XCTAssertTrue(model.t("Intel beta availability").contains(beta))
            XCTAssertTrue(model.t("Intel beta availability").contains(model.t("Beta")))
            #if arch(x86_64)
            XCTAssertTrue(model.platformRequirements.contains(beta))
            XCTAssertTrue(model.platformRequirements.contains("26"))
            XCTAssertFalse(model.platformRequirements.contains("Apple Silicon"))
            #else
            XCTAssertTrue(model.platformRequirements.contains("Apple Silicon"))
            XCTAssertFalse(model.platformRequirements.contains("Intel"))
            #endif
        }
    }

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
                         model.t("Keyboard shortcuts"), model.t("Beta"), model.t("Stable")]
                + OutputCheck.allCases.map({ model.t($0.label) }) {
                XCTAssertFalse(item.contains("\u{00B7}"))
            }
        }
    }
}
