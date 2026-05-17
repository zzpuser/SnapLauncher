import XCTest

final class AIAgentTests: XCTestCase {
    func testAllCases() {
        XCTAssertEqual(Set(AIAgent.allCases), [.claude, .codex])
    }

    func testBinariesAreSensible() {
        XCTAssertEqual(AIAgent.claude.binary, "claude")
        XCTAssertEqual(AIAgent.codex.binary, "codex")
    }

    func testDisplayNamesNonEmpty() {
        for agent in AIAgent.allCases {
            XCTAssertFalse(agent.displayName.isEmpty)
        }
    }

    func testInstallCommandsLookLikeShell() {
        for agent in AIAgent.allCases {
            let cmd = agent.installCommand
            XCTAssertFalse(cmd.isEmpty)
            XCTAssertTrue(cmd.contains("install"), "安装命令应当含 install 关键字：\(cmd)")
        }
    }

    func testDocsURLsHaveHost() {
        for agent in AIAgent.allCases {
            XCTAssertNotNil(agent.docsURL.host, "docsURL 缺 host：\(agent.docsURL)")
        }
    }

    func testRawValueRoundTrip() {
        for agent in AIAgent.allCases {
            XCTAssertEqual(AIAgent(rawValue: agent.rawValue), agent)
        }
    }
}

final class PreferredTerminalTests: XCTestCase {
    func testAllCasesCount() {
        XCTAssertEqual(PreferredTerminal.allCases.count, 3)
    }

    func testBundleIDsAreKnown() {
        XCTAssertEqual(PreferredTerminal.terminal.bundleID, "com.apple.Terminal")
        XCTAssertEqual(PreferredTerminal.ghostty.bundleID,  "com.mitchellh.ghostty")
        XCTAssertEqual(PreferredTerminal.iterm2.bundleID,   "com.googlecode.iterm2")
    }

    func testDisplayNamesNonEmpty() {
        for t in PreferredTerminal.allCases {
            XCTAssertFalse(t.displayName.isEmpty)
        }
    }

    func testTerminalAppIsInstalled() {
        // Terminal.app 在所有 macOS 上都自带
        XCTAssertTrue(PreferredTerminal.terminal.isInstalled)
    }
}
