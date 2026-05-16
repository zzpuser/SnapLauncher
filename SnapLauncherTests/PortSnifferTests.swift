import XCTest

final class PortSnifferTests: XCTestCase {
    private let sniffer = PortSniffer()

    func testNextJSStyle() {
        let line = "  ▲ Next.js 14.0.4\n  - Local:        http://localhost:3000"
        XCTAssertEqual(sniffer.firstPort(in: line), 3000)
    }

    func testViteStyle() {
        let line = "  ➜  Local:   http://localhost:5173/"
        XCTAssertEqual(sniffer.firstPort(in: line), 5173)
    }

    func testUvicornStyle() {
        let line = "INFO:     Uvicorn running on http://127.0.0.1:8000 (Press CTRL+C to quit)"
        XCTAssertEqual(sniffer.firstPort(in: line), 8000)
    }

    func testStreamlitStyle() {
        let line = "  Local URL: http://localhost:8501"
        XCTAssertEqual(sniffer.firstPort(in: line), 8501)
    }

    func testZeroBindAddress() {
        let line = "Listening on http://0.0.0.0:4000"
        XCTAssertEqual(sniffer.firstPort(in: line), 4000)
    }

    func testNoPort() {
        XCTAssertNil(sniffer.firstPort(in: "Compiling…"))
    }

    func testListeningWithoutURL() {
        let line = "Server listening on port 9000"
        XCTAssertEqual(sniffer.firstPort(in: line), 9000)
    }
}
