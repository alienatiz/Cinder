import XCTest
@testable import CinderPlatform
@testable import CinderAudio

final class PinnedOutputTests: XCTestCase {
    private let dac = OutputDevice(id: 10, uid: "dac", name: "DAC", transport: 0)

    func testDeviceIdentityIgnoresRenameAndListOrderButRejectsReattachment() {
        let speaker = OutputDevice(id: 2, uid: "internal", name: "Speakers", transport: 0)
        let renamed = OutputDevice(id: 10, uid: "dac", name: "Headphones", transport: 0)
        XCTAssertTrue([speaker, renamed].contains(where: dac.matches))
        XCTAssertFalse(dac.matches(speaker))
        XCTAssertFalse(dac.matches(OutputDevice(id: 10, uid: "other", name: "DAC", transport: 0)))
        XCTAssertFalse(dac.matches(OutputDevice(id: 20, uid: "dac", name: "DAC", transport: 0)))
        XCTAssertFalse(dac.matches(nil))
    }

    func testOnlyTheSelectedOutputAndItsOriginalFormatCanContinue() {
        let pin = PinnedOutput(device: dac, rate: 384000, channels: 2)
        XCTAssertTrue(pin.matches(id: 10, rate: 384000, channels: 2))
        XCTAssertFalse(pin.matches(id: 2, rate: 384000, channels: 2))
        XCTAssertFalse(pin.matches(id: nil, rate: 384000, channels: 2))
        XCTAssertFalse(pin.matches(id: 10, rate: 48000, channels: 2))
        XCTAssertFalse(pin.matches(id: 10, rate: 384000, channels: 1))
    }
}
