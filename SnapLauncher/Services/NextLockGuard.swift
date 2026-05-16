import Foundation
import AppKit

enum NextLockGuard {
    static let relativeLockPath = ".next/dev/lock"

    @MainActor
    @discardableResult
    static func clearIfNeeded(at projectPath: URL) -> Bool {
        let lockURL = projectPath.appendingPathComponent(relativeLockPath)
        guard FileManager.default.fileExists(atPath: lockURL.path) else { return true }

        let owners = lsofHolders(of: lockURL.path)
        if owners.isEmpty {
            try? FileManager.default.removeItem(at: lockURL)
            return true
        }

        let alert = NSAlert()
        alert.messageText = "Next.js 锁文件被占用"
        let summary = owners.map { "PID \($0.pid) — \($0.processName)" }.joined(separator: "\n")
        alert.informativeText = """
        \(lockURL.path) 正被以下进程占用：

        \(summary)

        是否结束这些进程并清除锁文件？
        """
        alert.alertStyle = .warning
        alert.addButton(withTitle: "结束并清除")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return false }

        for owner in owners {
            ProcessUtility.terminate(pid: owner.pid, signal: SIGKILL)
        }
        Thread.sleep(forTimeInterval: 0.2)
        try? FileManager.default.removeItem(at: lockURL)
        return true
    }

    private static func lsofHolders(of path: String) -> [PortOccupant] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = ["-F", "pcn", "--", path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do { try process.run() } catch { return [] }
        process.waitUntilExit()

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let text = String(data: data, encoding: .utf8) else { return [] }

        var results: [PortOccupant] = []
        var currentPID: Int32?
        var currentName: String = "unknown"
        for line in text.split(separator: "\n") {
            guard let first = line.first else { continue }
            let rest = String(line.dropFirst())
            switch first {
            case "p":
                if let pid = currentPID {
                    results.append(PortOccupant(pid: pid, processName: currentName))
                }
                currentPID = Int32(rest)
                currentName = "unknown"
            case "c":
                currentName = rest
            default:
                continue
            }
        }
        if let pid = currentPID {
            results.append(PortOccupant(pid: pid, processName: currentName))
        }
        return results
    }
}
