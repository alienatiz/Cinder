import XCTest
import CinderCore
import CinderStorage
@testable import CinderApp

final class EarphoneWidgetTests: XCTestCase {
    @MainActor func testSelectedFirstAndOnlySignalTimeSurvivesQuit() throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        XCTAssertEqual(model.widgetSnapshot(at: .now).profiles, [])
        try model.saveEarphone(id: nil, name: "A", targetMinutes: 120, captureSetup: true)
        let a = try XCTUnwrap(model.activeEarphone)
        try model.saveEarphone(id: nil, name: "B", targetMinutes: 60, captureSetup: true)
        let b = try XCTUnwrap(model.activeEarphone)
        XCTAssertEqual(model.widgetSnapshot(at: .now).profiles?.map(\.name), ["B", "A"])
        model.beginSessionRecord()
        var position = AudioSnapshot()
        position.elapsed = 6000
        position.sound = 4000
        model.updateSessionRecord(snapshot: position, force: true)
        model.updateSessionRecord(snapshot: position, force: true)
        model.finishSessionRecord(.stopped, snapshot: position)
        let snapshot = model.widgetSnapshot(at: .now, quitting: true)
        XCTAssertEqual(snapshot.phase, .idle)
        let profiles = try XCTUnwrap(snapshot.profiles)
        XCTAssertEqual(profiles.map(\.signalSeconds), [4000, 0])
        XCTAssertEqual(profiles.map(\.targetSeconds), [3600, 7200])
        XCTAssertEqual(profiles.map(\.progress), [1, 0])
        model.selectEarphone(a.id)
        XCTAssertEqual(model.widgetSnapshot(at: .now).profiles?.first?.id, a.id)
        model.deleteEarphone(b.id)
        XCTAssertEqual(model.widgetSnapshot(at: .now).profiles?.map(\.id), [a.id])
    }

    func testSnapshotsWithoutProfilesRemainReadable() throws {
        let legacy = WidgetSnapshot(date: .now, phase: .idle, language: "en")
        let data = try JSONEncoder().encode(legacy)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("profiles"))
        XCTAssertNil(try JSONDecoder().decode(WidgetSnapshot.self, from: data).profiles)
    }
}
