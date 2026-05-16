import Foundation
import AppKit

struct PortOccupant {
    let pid: Int32
    let processName: String
}

enum PortReclaimer {
    static func occupants(of port: Int) -> [PortOccupant] {
        let lsof = Process()
        lsof.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        lsof.arguments = ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN", "-F", "pcn"]
        let pipe = Pipe()
        lsof.standardOutput = pipe
        lsof.standardError = Pipe()
        do { try lsof.run() } catch { return [] }
        lsof.waitUntilExit()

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

    @MainActor
    static func reclaim(port: Int, projectName: String) -> Bool {
        let owners = occupants(of: port)
        guard !owners.isEmpty else { return true }

        let alert = NSAlert()
        alert.messageText = "端口 \(port) 已被占用"
        let summary = owners.map { "PID \($0.pid) — \($0.processName)" }.joined(separator: "\n")
        alert.informativeText = "重启 \(projectName) 需要使用端口 \(port)，但以下进程正占用它：\n\n\(summary)\n\n是否结束这些进程并继续？"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "结束并重启")
        alert.addButton(withTitle: "取消")
        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return false }

        for owner in owners {
            ProcessUtility.terminate(pid: owner.pid, signal: SIGKILL)
        }
        return true
    }
}
