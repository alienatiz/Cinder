import XCTest
import CinderStorage
@testable import CinderApp

final class PlayerWindowTests: XCTestCase {
    @MainActor func testSwitchesKeepOnePlayerVisibleAndTheSessionRunning() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(storage: SettingsStore(directory: directory), terminal: true)
        defer {
            model.shutdown()
            try? FileManager.default.removeItem(at: directory)
        }
        model.state = .playing
        model.selectedUID = "test-dac"
        model.tab = 2
        var visible: Set<String> = ["main"]
        model.presentWindow = { [weak model] destination in
            guard let window = PlayerWindow(destination) else { return }
            model?.selectWindow(destination)
            window.show(open: { visible.insert($0) }, dismiss: {
                visible.remove($0)
                XCTAssertFalse(visible.isEmpty)
            })
        }
        for destination in [TerminalWindow.compact, .compact, .main, .quick, .compact,
                            .music, .compact, .output, .compact, .settings, .compact, .theme] {
            let priorTab = model.tab
            _ = try model.controlBurnIn(.window(destination))
            XCTAssertEqual(visible, [destination == .compact ? "compact" : "main"])
            XCTAssertEqual(model.tab, destination.tab ?? priorTab)
            XCTAssertEqual(model.state, .playing)
            XCTAssertEqual(model.selectedUID, "test-dac")
        }
    }

    func testHidingDoesNotRequestAnotherWindow() {
        XCTAssertNil(PlayerWindow(.hide))
    }
}
