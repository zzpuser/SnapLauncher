import XCTest

final class PortLookupParseTests: XCTestCase {
    func testSinglePort() {
        let out = """
        p52585
        f16
        n*:3000
        """
        XCTAssertEqual(PortLookup.parsePorts(fromLsofFOutput: out), [3000])
    }

    func testMultiplePortsDeduplicated() {
        // Next.js HMR + 主端口的典型场景：n*:3000 + n127.0.0.1:3000 + 高 HMR 端口
        let out = """
        p52585
        f16
        n*:3000
        f17
        n127.0.0.1:3000
        p52586
        f4
        n*:49301
        """
        XCTAssertEqual(PortLookup.parsePorts(fromLsofFOutput: out), [3000, 49301])
    }

    func testIPv6BracketAddress() {
        let out = """
        p1
        f5
        n[::1]:8080
        """
        XCTAssertEqual(PortLookup.parsePorts(fromLsofFOutput: out), [8080])
    }

    func testEmptyInput() {
        XCTAssertEqual(PortLookup.parsePorts(fromLsofFOutput: ""), [])
    }

    func testIgnoresNonPortLines() {
        let out = """
        COMMAND PID USER ...
        garbage line
        p123
        f9
        n*:5173
        """
        XCTAssertEqual(PortLookup.parsePorts(fromLsofFOutput: out), [5173])
    }

    func testInvalidPortStringIgnored() {
        let out = """
        n*:abc
        n*:0
        n127.0.0.1:8000
        """
        XCTAssertEqual(PortLookup.parsePorts(fromLsofFOutput: out), [8000])
    }
}
