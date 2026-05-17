import Foundation
import AppKit

enum TerminalLauncherError: LocalizedError {
    case appNotInstalled(PreferredTerminal)
    case scriptFailed(String)
    case launchFailed(String)

    var errorDescription: String? {
        switch self {
        case .appNotInstalled(let t): return "未检测到 \(t.displayName)，请先安装或换一个默认终端。"
        case .scriptFailed(let m):    return "调用终端失败：\(m)"
        case .launchFailed(let m):    return "启动终端失败：\(m)"
        }
    }
}

enum TerminalLauncher {
    /// 用首选终端开新窗口，cd 到 directory 后执行 command。
    static func open(directory: URL, command: String, using terminal: PreferredTerminal) throws {
        guard terminal.isInstalled else { throw TerminalLauncherError.appNotInstalled(terminal) }
        let dir = directory.path
        let combined = "cd \(singleQuoted(dir)) && \(command)"
        switch terminal {
        case .terminal: try openTerminalApp(script: combined)
        case .iterm2:   try openITerm2(script: combined)
        case .ghostty:  try openGhostty(directory: dir, command: command)
        }
    }

    // MARK: - Terminal.app

    private static func openTerminalApp(script combined: String) throws {
        let escaped = appleScriptEscape(combined)
        let source = """
        tell application "Terminal"
            activate
            do script "\(escaped)"
        end tell
        """
        try runAppleScript(source)
    }

    // MARK: - iTerm2

    private static func openITerm2(script combined: String) throws {
        let escaped = appleScriptEscape(combined)
        let source = """
        tell application "iTerm"
            activate
            create window with default profile command "/bin/zsh -ilc \\"\(escaped)\\""
        end tell
        """
        try runAppleScript(source)
    }

    // MARK: - Ghostty

    private static func openGhostty(directory: String, command: String) throws {
        // 让 ghostty 启动后保持 shell 不退出，方便用户继续输入。
        let inner = "cd \(singleQuoted(directory)) && \(command); exec zsh -l"
        let task = Process()
        task.launchPath = "/usr/bin/open"
        task.arguments = ["-na", "Ghostty", "--args", "-e", "/bin/zsh", "-lc", inner]
        let pipe = Pipe()
        task.standardError = pipe
        do {
            try task.run()
        } catch {
            throw TerminalLauncherError.launchFailed(error.localizedDescription)
        }
        task.waitUntilExit()
        if task.terminationStatus != 0 {
            let data = pipe.fileHandleForReading.availableData
            let msg = String(data: data, encoding: .utf8) ?? "open -na Ghostty 退出码 \(task.terminationStatus)"
            throw TerminalLauncherError.launchFailed(msg)
        }
    }

    // MARK: - Helpers

    private static func runAppleScript(_ source: String) throws {
        var errorInfo: NSDictionary?
        guard let script = NSAppleScript(source: source) else {
            throw TerminalLauncherError.scriptFailed("AppleScript 源构造失败")
        }
        script.executeAndReturnError(&errorInfo)
        if let info = errorInfo {
            let msg = (info[NSAppleScript.errorMessage] as? String)
                ?? info.description
            throw TerminalLauncherError.scriptFailed(msg)
        }
    }

    /// POSIX 单引号包裹：把所有 ' 替换为 '\''，再两端加 '。
    static func singleQuoted(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// AppleScript do script 里要 escape 反斜杠和双引号。
    static func appleScriptEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
         .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
