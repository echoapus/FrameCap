import XCTest
@testable import FrameCap

final class TimecodeTests: XCTestCase {
    func testRoundingAndLimits() {
        XCTAssertEqual(Timecode.string(59.9996), "00:01:00.000")
        XCTAssertEqual(Timecode.string(3661.5), "01:01:01.500")
        XCTAssertEqual(Timecode.string(-0.01), "00:00:00.000")
        XCTAssertEqual(Timecode.string(.nan), "00:00:00.000")
        XCTAssertEqual(Timecode.string(1e16), "99:59:59.999")
    }
}
