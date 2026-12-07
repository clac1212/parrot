import XCTest
@testable import ParrotCore

final class MicrophoneRelayTests: XCTestCase {
    func testTheMacRecordsUntilTheIPhonesFirstBuffer() {
        let gate = Gate()
        var delivered: [String] = []
        let g = gate.open()
        XCTAssertFalse(gate.pass(.standIn, g) { delivered.append("mac") })
        XCTAssertTrue(gate.pass(.remote, g) { delivered.append("iphone") }, "the iPhone takes over")
        XCTAssertFalse(gate.pass(.standIn, g) { delivered.append("mac") }, "the Mac's is dropped once the iPhone delivers")
        XCTAssertFalse(gate.pass(.remote, g) { delivered.append("iphone") }, "taken over once")
        XCTAssertEqual(delivered, ["mac", "iphone", "iphone"])
        XCTAssertNotNil(gate.close())
    }

    func testNothingFromAnEarlierRecordingNorAfterTheRelease() {
        let gate = Gate()
        var delivered = 0
        let first = gate.open()
        XCTAssertNil(gate.close(), "the iPhone never answered")
        // The iPhone answers after the release: dropped.
        gate.pass(.remote, first) { delivered += 1 }
        let second = gate.open()
        // A late buffer from the first recording: dropped.
        gate.pass(.remote, first) { delivered += 1 }
        gate.pass(.standIn, second) { delivered += 1 }
        XCTAssertEqual(delivered, 1)
    }

    /// AirPods give exact zeros for half a second (fork-007): the Mac's
    /// microphone records until a buffer with sound in it.
    func testTakesOverOnlyWithSound() {
        let gate = Gate()
        var delivered: [String] = []
        let g = gate.open()
        gate.pass(.remote, g, sounds: false) { delivered.append("zeros") }
        gate.pass(.standIn, g) { delivered.append("mac") }
        XCTAssertTrue(gate.pass(.remote, g) { delivered.append("headset") })
        gate.pass(.remote, g, sounds: false) { delivered.append("headset quiet") }
        XCTAssertEqual(delivered, ["mac", "headset", "headset quiet"], "silence is kept once it took over")
    }

    func testTheIPhoneWakingUpDoesNotDiscardTheRecording() {
        let gate = Gate()
        var discarded = false
        let g = gate.open()
        gate.pass(.remote, g, switching: false) { discarded = true }
        XCTAssertFalse(discarded, "a route change on the iPhone before it records is not the recording's")
        gate.pass(.remote, g) {}
        gate.pass(.remote, g, switching: false) { discarded = true }
        XCTAssertTrue(discarded, "once it records, losing it does discard")
    }
}
