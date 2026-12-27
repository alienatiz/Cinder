import CoreAudio
import SwiftUI
import XCTest
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class OutputVerificationTests: XCTestCase {
    private func output(_ uid: String) -> OutputDevice {
        OutputDevice(id: 0, uid: uid, name: "NICEHCK PureAural", transport: kAudioDeviceTransportTypeUSB)
    }

    @MainActor func testModelEvidenceIsSeparateFromLocalDeviceAndReportedRates() throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.devices = [output("first"), output("second")]
        model.selectedUID = "first"
        let details = OutputDeviceDetails(manufacturer: "NICEHCK", sampleRate: 384000, outputChannels: 2,
                                          availableSampleRates: [44100...384000])
        model.outputDetails = details
        let tested = try XCTUnwrap(model.verifiedOutput)
        XCTAssertEqual(tested.paths.map(\.device), [48000, 384000, 384000])
        XCTAssertEqual(tested.paths.map(\.render), [48000, 384000, 192000])
        XCTAssertFalse(tested.matches(output("first"), nil))
        XCTAssertFalse(tested.matches(OutputDevice(id: 0, uid: "third", name: tested.name, transport: 0), details))
        XCTAssertTrue(model.localOutputChecks.isEmpty)
        for rate in [44100.0, 48000, 96000, 192000, 384000] {
            model.outputLog.record(uid: "first", plan: try XCTUnwrap(PlaybackRate(device: rate)),
                                   seconds: 15, check: true, flagged: false)
        }
        for language in ["en", "ko", "ja"] {
            model.language = language
            for scheme in [ColorScheme.light, .dark] {
                let view = OutputDeviceInfoView(model: model).frame(width: 1002).environment(\.colorScheme, scheme)
                XCTAssertLessThanOrEqual(NSHostingView(rootView: view).fittingSize.height, 540)
            }
        }
        model.selectedUID = "second"
        XCTAssertTrue(model.localOutputChecks.isEmpty)
        model.clearOutputLog(for: "first")
        XCTAssertEqual(model.outputLog.entries.count, 5)
        model.selectedUID = "first"
        model.clearOutputLog(for: "first")
        XCTAssertTrue(model.localOutputChecks.isEmpty)
        XCTAssertNotNil(model.verifiedOutput)
        XCTAssertTrue(model.sessionHistory.records.isEmpty)
    }

    func testNoCreditForSilencePartialPlaybackStaleRouteOrResumedSeconds() throws {
        let plan = try XCTUnwrap(PlaybackRate(device: 384000, compatibility: true))
        var observation = OutputObservation(output: output("one"), plan: plan, startSignal: 60, check: false)
        var log = OutputPlaybackLog()
        var sample = AudioSnapshot()
        sample.sound = 65
        sample.finished = true
        observation.observe(sample, diagnostics: nil)
        observation.finish(sample, output: output("one"), rate: 384000, log: &log)
        XCTAssertTrue(log.entries.isEmpty)
        sample.peakDB = -65
        observation.observe(sample, diagnostics: nil)
        observation.finish(sample, output: output("two"), rate: 384000, log: &log)
        observation.finish(sample, output: output("one"), rate: 48000, log: &log)
        sample.finished = false
        observation.finish(sample, output: output("one"), rate: 384000, log: &log)
        sample.finished = true
        sample.sound = 64
        observation.finish(sample, output: output("one"), rate: 384000, log: &log)
        XCTAssertTrue(log.entries.isEmpty)
        var recorder = SessionRecorder(settings: SessionSettings(), outputName: "DAC", now: Date(), uptime: 0)
        recorder.noteOverflow(1)
        sample.sound = 75
        observation.observe(sample, diagnostics: recorder.record.diagnostics)
        observation.finish(sample, output: output("one"), rate: 384000, log: &log)
        let entry = try XCTUnwrap(log.entries.first)
        XCTAssertEqual(entry.seconds, 15)
        XCTAssertTrue(entry.flagged)
        XCTAssertEqual(entry.render, 192000)
        XCTAssertEqual(entry.device, 384000)
    }

    func testPersistsRatePairsDeduplicatesAndPreservesCorruptFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        var log = try OutputPlaybackLog.load(from: dir)
        for uid in ["a", "b"] {
            for reduced in [true, false, true] {
                log.record(uid: uid, plan: try XCTUnwrap(PlaybackRate(device: 384000, compatibility: reduced)),
                           seconds: 30, check: true, flagged: false)
            }
        }
        XCTAssertEqual(log.entries.count, 4)
        log.clear(uid: "a")
        XCTAssertEqual(log.entries.map(\.uid), ["b", "b"])
        try log.save(to: dir)
        XCTAssertEqual(try OutputPlaybackLog.load(from: dir), log)
        for i in 0...104 {
            log.record(uid: String(i), plan: try XCTUnwrap(PlaybackRate(device: 48000)),
                       seconds: 5, check: true, flagged: false)
        }
        XCTAssertEqual(log.entries.count, 100)
        let url = dir.appendingPathComponent("swift-output-checks-v1.json")
        let damaged = Data("broken".utf8)
        try damaged.write(to: url)
        XCTAssertThrowsError(try OutputPlaybackLog.load(from: dir))
        XCTAssertEqual(try Data(contentsOf: url), damaged)
    }
}
