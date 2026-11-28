import XCTest
@testable import AutoService

final class ShellTests: XCTestCase {
    func testCapturesOutputLargerThanPipeBuffer() throws {
        let result = try Shell.run("/usr/bin/seq", ["1", "50000"])

        XCTAssertEqual(result.exitCode, 0)
        XCTAssertTrue(result.stdout.hasSuffix("50000\n"))
        XCTAssertTrue(result.stderr.isEmpty)
    }
}
