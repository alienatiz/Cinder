import SwiftUI
import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp

final class ChangelogLayoutTests: XCTestCase {
    @MainActor func testEachPublicVersionFitsOneSheetInEveryLanguage() throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: directory))
        defer { model.shutdown(); try? FileManager.default.removeItem(at: directory) }

        XCTAssertEqual(model.releases.first?.version, Identity.version)
        // DetailSheet is 1050 × 640. Reserve space for margins, the title and version controls.
        for release in model.releases {
            for language in ["en", "ko", "ja"] {
                let context = "\(release.version), \(language)"
                let entries = try XCTUnwrap(release.changes[language], context)
                XCTAssertFalse(entries.isEmpty, context)
                XCTAssertEqual(entries.count, release.changes["en"]?.count, context)
                let view = NSHostingView(rootView: ReleaseSummary(entries: entries).frame(width: 1002))
                XCTAssertLessThanOrEqual(view.fittingSize.height, 480, context)
            }
        }
    }
}
