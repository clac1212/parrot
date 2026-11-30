import XCTest
@testable import ParrotCore

final class SelfCheckTests: XCTestCase {
    func testTheShareIsOfOneCore() {
        XCTAssertEqual(SelfCheck.share(cpu: 36, over: 3600), 0.01, accuracy: 1e-9)
        XCTAssertEqual(SelfCheck.share(cpu: 1, over: 0), 0)
    }

    func testTheProcessCPUTimeGrows() {
        let before = SelfCheck.cpuSeconds()
        var x = 0.0
        for i in 0..<5_000_000 { x += sqrt(Double(i)) }
        XCTAssertGreaterThan(x, 0)
        XCTAssertGreaterThan(SelfCheck.cpuSeconds(), before)
    }
}
