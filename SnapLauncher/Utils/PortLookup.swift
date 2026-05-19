import Foundation

/// 用 lsof + pgrep 查 PID 进程组当前监听的 TCP 端口。
/// 用于 App 重启后接管孤儿进程时反查端口。
enum PortLookup {
    /// 查指定进程组监听的所有 TCP 端口，按端口号升序。
    static func listeningPorts(forProcessGroup leaderPID: Int32) -> [Int] {
        let pids = processGroupPIDs(leader: leaderPID)
        guard !pids.isEmpty else { return [] }
        let pidArg = pids.map(String.init).joined(separator: ",")
        return queryListeningPorts(pidArg: pidArg)
    }

    /// 用最小端口启发选主端口：dev server 主端口通常 < 10000，HMR / inspector 是高随机端口。
    static func primaryListeningPort(forProcessGroup leaderPID: Int32) -> Int? {
        listeningPorts(forProcessGroup: leaderPID).first
    }

    /// 单独测试用：解析 lsof -F 输出，提取端口集合（去重 + 升序）。
    static func parsePorts(fromLsofFOutput text: String) -> [Int] {
        var ports: Set<Int> = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) where line.hasPrefix("n") {
            let stripped = line.dropFirst()
            if let colon = stripped.lastIndex(of: ":") {
                let portStr = stripped[stripped.index(after: colon)...]
                if let p = Int(portStr), p > 0 { ports.insert(p) }
            }
        }
        return ports.sorted()
    }

    // MARK: - Privates

    private static func processGroupPIDs(leader: Int32) -> [Int32] {
        let output = runCapturingStdout(path: "/usr/bin/pgrep", args: ["-g", "\(leader)"])
        guard let output else { return [leader] }
        let parsed = output.split(separator: "\n").compactMap { Int32($0) }
        return parsed.isEmpty ? [leader] : parsed
    }

    private static func queryListeningPorts(pidArg: String) -> [Int] {
        // -a 关键：跟 -p / -iTCP / -sTCP 做 AND；否则 lsof 取并集污染输出
        let output = runCapturingStdout(
            path: "/usr/sbin/lsof",
            args: ["-nP", "-a", "-p", pidArg, "-iTCP", "-sTCP:LISTEN", "-Fn"]
        )
        guard let output else { return [] }
        return parsePorts(fromLsofFOutput: output)
    }

    private static func runCapturingStdout(path: String, args: [String]) -> String? {
        let task = Process()
        task.launchPath = path
        task.arguments = args
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = Pipe()
        do {
            try task.run()
            task.waitUntilExit()
        } catch {
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)
    }
}
