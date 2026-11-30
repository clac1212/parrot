import XCTest
@testable import ParrotCore

final class MediaPauseTests: XCTestCase {
    func testParsesAStreamLine() {
        let line = #"{"type":"data","diff":false,"payload":{"bundleIdentifier":"com.spotify.client","playing":true,"title":"x"}}"#
        XCTAssertEqual(MediaPause.parse(Data(line.utf8)), .init(app: "com.spotify.client", playing: true))
    }

    func testAnEmptyPayloadIsNothingPlaying() {
        let line = #"{"type":"data","diff":false,"payload":{}}"#
        XCTAssertEqual(MediaPause.parse(Data(line.utf8)), .init(app: nil, playing: false))
    }

    func testGarbageIsIgnored() {
        XCTAssertNil(MediaPause.parse(Data("not json".utf8)))
    }

    /// A stream that exits must not leave its reader spinning at EOF.
    func testReadingStopsAtTheEndOfTheStream() throws {
        final class Count: @unchecked Sendable {
            let lock = NSLock()
            var chunks = 0, bytes = 0
        }
        let count = Count()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/echo")
        process.arguments = ["hi"]
        let out = Pipe()
        process.standardOutput = out
        MediaPause.read(out.fileHandleForReading) { data in
            count.lock.lock(); count.chunks += 1; count.bytes += data.count; count.lock.unlock()
        }
        try process.run()
        process.waitUntilExit()
        Thread.sleep(forTimeInterval: 0.3)
        count.lock.lock(); defer { count.lock.unlock() }
        XCTAssertEqual(count.bytes, 3)
        XCTAssertLessThanOrEqual(count.chunks, 3, "nothing after the end")
        XCTAssertNil(out.fileHandleForReading.readabilityHandler, "the handler is gone at EOF")
    }
}
