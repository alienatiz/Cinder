import XCTest
import CoreAudio
import SwiftUI
import CinderAudio
import CinderCore
import CinderStorage
@testable import CinderPlatform
@testable import CinderApp

final class MusicFormatTests: XCTestCase {
    @MainActor func testOnlyDifferentKnownPlayableRatesShowConversion() {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.devices = [OutputDevice(id: 0, uid: "dac", name: "Test DAC", transport: 0)]
        model.selectedUID = "dac"
        for rate: Double? in [nil, 0, 8000, 44100, 48000, 192000, 352800, 384000, 768000, 800000] {
            model.outputDetails = OutputDeviceDetails(manufacturer: nil, sampleRate: rate, outputChannels: 2,
                                                      availableSampleRates: [44100...384000])
            for lang in ["ko", "en", "ja"] {
                model.language = lang
                let note = model.conversionNote(from: 44100)
                if let rate, [48000, 192000, 352800, 384000, 768000].contains(rate) {
                    XCTAssertTrue(note?.contains(AppModel.sampleRateText(rate == 768000 ? 384000 : rate)) == true)
                    XCTAssertFalse(note?.contains("%@") == true)
                } else {
                    XCTAssertNil(note)
                }
                XCTAssertNil(model.conversionNote(from: 0))
            }
        }
        model.outputDetails = OutputDeviceDetails(manufacturer: nil, sampleRate: 48000, outputChannels: 2,
                                                  availableSampleRates: [])
        model.selectedUID = ""
        XCTAssertNil(model.conversionNote(from: 44100))
        XCTAssertNil(model.musicOutputRate)
    }

    @MainActor func testUnknownSourceFieldsAreOmitted() {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        model.language = "en"
        XCTAssertEqual(model.musicFormat(codec: "AAC", bits: 0, rate: 48000, channels: 2), "AAC  48 kHz  2 ch")
        XCTAssertEqual(model.musicFormat(codec: "Unknown", bits: 0, rate: 0, channels: 0), "")
        model.language = "ko"
        XCTAssertEqual(model.musicFormat(codec: "FLAC", bits: 24, rate: 96000, channels: 1), "FLAC  24비트  96 kHz  1채널")
    }

    func testPhysicalPCMUsesValidBitsAndRejectsUnknownFormats() throws {
        var stream = AudioStreamBasicDescription()
        XCTAssertNil(PhysicalOutput(stream))
        stream.mSampleRate = 384000
        stream.mChannelsPerFrame = 2
        stream.mBitsPerChannel = 16
        stream.mBytesPerFrame = 8
        stream.mFormatID = kAudioFormatLinearPCM
        XCTAssertEqual(PhysicalOutput(stream)?.pcmBitRate, 12_288_000)
        stream.mBitsPerChannel = 24
        XCTAssertEqual(PhysicalOutput(stream)?.pcmBitRate, 18_432_000)
        stream.mBitsPerChannel = 0
        XCTAssertNil(PhysicalOutput(stream)?.pcmBitRate)
        stream.mFormatID = kAudioFormatMPEG4AAC
        XCTAssertNil(PhysicalOutput(stream))
    }

    @MainActor func testFormatRowsHandleUnavailableHardware() throws {
        let store = SettingsStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = AppModel(storage: store)
        defer { model.shutdown(); try? FileManager.default.removeItem(at: store.directory) }
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/CinderApp/Resources/preset-balanced.flac")
        let source = try XCTUnwrap(MusicInspection.inspect([file.path]).first)
        for language in ["ko", "en", "ja"] {
            model.language = language
            let view = FormatComparison(model: model, source: source, output: nil).frame(width: 510)
            XCTAssertLessThanOrEqual(NSHostingView(rootView: view).fittingSize.height, 340)
        }
    }

    func testEveryBuiltInTrackMatchesTheDisplayedSourceFormat() throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/CinderApp/Resources")
        for preset in PresetMusic.allCases {
            let file = resources.appendingPathComponent(preset.filename)
            let track = try XCTUnwrap(MusicInspection.inspect([file.path]).first)
            XCTAssertNil(track.issue)
            XCTAssertEqual(track.format, "FLAC")
            XCTAssertEqual(track.bits, 24)
            XCTAssertEqual(track.sampleRate, 48000)
            XCTAssertEqual(track.channels, 2)
            XCTAssertEqual(track.pcmBitRate, 2_304_000)
            let encoded = try XCTUnwrap(track.fileBitRate)
            XCTAssertGreaterThan(encoded, 0)
            XCTAssertLessThan(encoded, try XCTUnwrap(track.pcmBitRate))
        }
    }
}
