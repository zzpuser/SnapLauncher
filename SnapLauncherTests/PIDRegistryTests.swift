import XCTest

final class PIDRecordCodableTests: XCTestCase {
    func testLegacyJSONWithoutPortDecodes() throws {
        let legacy = """
        {
          "projectID": "00000000-0000-0000-0000-000000000001",
          "pid": 12345,
          "startedAt": 0
        }
        """.data(using: .utf8)!
        let decoder = JSONDecoder()
        let rec = try decoder.decode(PIDRecord.self, from: legacy)
        XCTAssertEqual(rec.pid, 12345)
        XCTAssertNil(rec.port)
    }

    func testNewJSONWithPortDecodes() throws {
        let json = """
        {
          "projectID": "00000000-0000-0000-0000-000000000001",
          "pid": 6789,
          "startedAt": 0,
          "port": 3000
        }
        """.data(using: .utf8)!
        let rec = try JSONDecoder().decode(PIDRecord.self, from: json)
        XCTAssertEqual(rec.pid, 6789)
        XCTAssertEqual(rec.port, 3000)
    }

    func testRoundTrip() throws {
        let original = PIDRecord(
            projectID: UUID(),
            pid: 42,
            startedAt: Date(timeIntervalSince1970: 0),
            port: 5173
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(PIDRecord.self, from: data)
        XCTAssertEqual(decoded.pid, 42)
        XCTAssertEqual(decoded.port, 5173)
    }
}
