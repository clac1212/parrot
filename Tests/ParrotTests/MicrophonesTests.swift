import CoreAudio
import XCTest
@testable import ParrotCore

final class MicrophonesTests: XCTestCase {
    private let mac = Microphones.Mic(id: "BuiltInMicrophoneDevice", device: 80, name: "Micro MacBook Pro", kind: .mac)
    private let phone = Microphones.Mic(id: "iphone-uid", device: 120, name: "Micro de « iPhone de César »", kind: .iPhone)

    func testTheLabelsAreShort() {
        XCTAssertEqual(mac.label, "Mac")
        XCTAssertEqual(phone.label, "iPhone de César")
        XCTAssertEqual(Microphones.label(name: "iPhone Microphone", kind: .iPhone), "iPhone Microphone")
        XCTAssertEqual(Microphones.label(name: "Studio Display Microphone", kind: .wired), "Studio Display Microphone")
    }

    func testOffersTheMacTheIPhoneHeadsetsAndWiredOnes() {
        XCTAssertEqual(Microphones.kind(transport: kAudioDeviceTransportTypeBuiltIn), .mac)
        XCTAssertEqual(Microphones.kind(transport: kAudioDeviceTransportTypeContinuityCaptureWireless), .iPhone)
        XCTAssertEqual(Microphones.kind(transport: kAudioDeviceTransportTypeContinuityCaptureWired), .iPhone)
        XCTAssertEqual(Microphones.kind(transport: kAudioDeviceTransportTypeUSB), .wired)
        // Through the relay, which covers its first half-second (fork-007).
        XCTAssertEqual(Microphones.kind(transport: kAudioDeviceTransportTypeBluetooth), .headset)
        XCTAssertEqual(Microphones.kind(transport: kAudioDeviceTransportTypeBluetoothLE), .headset)
        XCTAssertTrue(Microphones.Kind.headset.wakes)
        XCTAssertTrue(Microphones.Kind.iPhone.wakes)
        XCTAssertFalse(Microphones.Kind.mac.wakes)
        XCTAssertNil(Microphones.kind(transport: kAudioDeviceTransportTypeVirtual))
        XCTAssertNil(Microphones.kind(transport: kAudioDeviceTransportTypeAggregate))
    }

    func testTheChosenOneWhileItIsThereElseTheSystems() {
        XCTAssertEqual(Microphones.resolve(chosen: "iphone-uid", available: [mac, phone]), 120)
        // The iPhone went out of range: macOS's input, as if nothing was chosen.
        XCTAssertNil(Microphones.resolve(chosen: "iphone-uid", available: [mac]))
        XCTAssertNil(Microphones.resolve(chosen: nil, available: [mac, phone]))
    }

    func testTheChoiceIsSavedAndOlderFilesStillLoad() throws {
        var settings = Settings()
        settings.audio.microphone = "iphone-uid"
        let data = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(Settings.self, from: data).audio.microphone, "iphone-uid")
        XCTAssertNil(try JSONDecoder().decode(Settings.self, from: Data(#"{"audio":{}}"#.utf8)).audio.microphone)
    }
}
