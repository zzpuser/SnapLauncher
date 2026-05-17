import XCTest

final class TerminalLauncherTests: XCTestCase {
    func testSingleQuotedSimplePath() {
        XCTAssertEqual(TerminalLauncher.singleQuoted("/Users/zzp/Work"), "'/Users/zzp/Work'")
    }

    func testSingleQuotedPathWithSpaces() {
        XCTAssertEqual(TerminalLauncher.singleQuoted("/Users/zzp/My Work"), "'/Users/zzp/My Work'")
    }

    func testSingleQuotedPathWithSingleQuote() {
        // POSIX 单引号内无法转义 '；标准做法是 '\''
        XCTAssertEqual(TerminalLauncher.singleQuoted("/tmp/o'reilly"), "'/tmp/o'\\''reilly'")
    }

    func testSingleQuotedEmpty() {
        XCTAssertEqual(TerminalLauncher.singleQuoted(""), "''")
    }

    func testAppleScriptEscapeDoubleQuote() {
        XCTAssertEqual(TerminalLauncher.appleScriptEscape("echo \"hi\""), "echo \\\"hi\\\"")
    }

    func testAppleScriptEscapeBackslash() {
        XCTAssertEqual(TerminalLauncher.appleScriptEscape("a\\b"), "a\\\\b")
    }

    func testAppleScriptEscapeMixed() {
        // \" 先转义 \ 再转义 " → \\\\\\\"
        XCTAssertEqual(TerminalLauncher.appleScriptEscape("\\\""), "\\\\\\\"")
    }
}
