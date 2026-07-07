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
        // 旧版 JSON 无 startTime 字段，应解码为 nil。
        XCTAssertNil(rec.startTime)
    }

    func testJSONWithStartTimeDecodes() throws {
        let json = """
        {
          "projectID": "00000000-0000-0000-0000-000000000001",
          "pid": 6789,
          "startedAt": 0,
          "port": 3000,
          "startTime": 1700000000.5
        }
        """.data(using: .utf8)!
        let rec = try JSONDecoder().decode(PIDRecord.self, from: json)
        XCTAssertEqual(rec.startTime, 1700000000.5)
    }

    func testStartTimeRoundTrip() throws {
        let original = PIDRecord(
            projectID: UUID(),
            pid: 42,
            startedAt: Date(timeIntervalSince1970: 0),
            port: 5173,
            startTime: 1234.5
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(PIDRecord.self, from: data)
        XCTAssertEqual(decoded.startTime, 1234.5)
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

final class ProcessUtilityTests: XCTestCase {
    func testStartTimeOfSelfIsReasonable() {
        let start = ProcessUtility.startTime(of: getpid())
        let now = Date().timeIntervalSince1970
        let value = try? XCTUnwrap(start)
        XCTAssertNotNil(value)
        guard let value else { return }
        // 本进程启动时间应为正、且不晚于当前（留 2 秒容差）。
        XCTAssertGreaterThan(value, 0)
        XCTAssertLessThanOrEqual(value, now + 2)
        // 且不应早于一天前（合理性下界，避免误取到 0 值）。
        XCTAssertGreaterThan(value, now - 86_400)
    }

    func testStartTimeOfNonexistentPIDIsNil() {
        // 极不可能存在的 PID。
        XCTAssertNil(ProcessUtility.startTime(of: 999_999))
    }

    func testGroupAliveForOwnGroupIsTrue() {
        XCTAssertTrue(ProcessUtility.groupAlive(pgid: getpgrp()))
    }

    func testGroupAliveForNonexistentGroupIsFalse() {
        XCTAssertFalse(ProcessUtility.groupAlive(pgid: 999_999))
    }

    func testIsAliveForSelfIsTrue() {
        XCTAssertTrue(ProcessUtility.isAlive(pid: getpid()))
    }

    func testIsAliveForNonexistentPIDIsFalse() {
        XCTAssertFalse(ProcessUtility.isAlive(pid: 999_999))
    }
}
