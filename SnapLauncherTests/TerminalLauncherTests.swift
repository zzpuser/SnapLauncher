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

    // MARK: - iTermShellCommand / iTermAppleScriptSource

    func testITermShellCommandWrapsWithSingleQuotes() {
        let combined = "echo hello"
        XCTAssertEqual(TerminalLauncher.iTermShellCommand(combined), "/bin/zsh -ilc 'echo hello'")
    }

    /// combined 命令里带双引号：因为最终整体被单引号包裹，双引号无需在 shell 层转义，
    /// 原样出现在单引号内即可；再往外嵌入 AppleScript 字符串时才需要转义成 \"。
    func testITermShellCommandWithDoubleQuotes() {
        let combined = "echo \"hi there\""
        let shellCommand = TerminalLauncher.iTermShellCommand(combined)
        XCTAssertEqual(shellCommand, "/bin/zsh -ilc 'echo \"hi there\"'")

        let source = TerminalLauncher.iTermAppleScriptSource(combined: combined)
        XCTAssertTrue(source.contains("command \"/bin/zsh -ilc 'echo \\\"hi there\\\"'\""))
    }

    /// combined 命令里带路径中的单引号（例如 cd 目标目录名含 '）：
    /// singleQuoted 会把内部单引号替换成 '\''，最终整体仍是一条合法的单引号字符串。
    func testITermShellCommandWithSingleQuoteInPath() {
        let dir = "/tmp/o'reilly"
        let combined = "cd \(TerminalLauncher.singleQuoted(dir)) && ls"
        let shellCommand = TerminalLauncher.iTermShellCommand(combined)
        XCTAssertEqual(
            shellCommand,
            "/bin/zsh -ilc 'cd '\\''/tmp/o'\\''\\'\\'''\\''reilly'\\'' && ls'"
        )
    }

    /// combined 命令里带 $VAR 和反引号：因为处于单引号内，zsh 不会做变量展开 / 命令替换，
    /// 断言这些字符原样以字面量出现在最终 AppleScript 源码里。
    func testITermShellCommandDollarAndBacktickNotExpanded() {
        let combined = "echo $HOME `whoami`"
        let shellCommand = TerminalLauncher.iTermShellCommand(combined)
        XCTAssertEqual(shellCommand, "/bin/zsh -ilc 'echo $HOME `whoami`'")

        let source = TerminalLauncher.iTermAppleScriptSource(combined: combined)
        XCTAssertTrue(source.contains("'echo $HOME `whoami`'"))
    }

    /// combined 命令里带反斜杠：先在 shell 层被单引号原样保留，
    /// 再嵌入 AppleScript 字符串时反斜杠本身需要被转义为 \\\\。
    func testITermShellCommandWithBackslash() {
        let combined = "echo a\\b"
        let shellCommand = TerminalLauncher.iTermShellCommand(combined)
        XCTAssertEqual(shellCommand, "/bin/zsh -ilc 'echo a\\b'")

        let source = TerminalLauncher.iTermAppleScriptSource(combined: combined)
        XCTAssertTrue(source.contains("command \"/bin/zsh -ilc 'echo a\\\\b'\""))
    }

    func testITermAppleScriptSourceStructure() {
        let source = TerminalLauncher.iTermAppleScriptSource(combined: "echo hi")
        XCTAssertTrue(source.contains("tell application \"iTerm\""))
        XCTAssertTrue(source.contains("activate"))
        XCTAssertTrue(source.contains("create window with default profile command \"/bin/zsh -ilc 'echo hi'\""))
        XCTAssertTrue(source.contains("end tell"))
    }
}
