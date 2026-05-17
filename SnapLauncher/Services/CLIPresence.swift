import Foundation

/// 检查 CLI 是否在用户登录 shell PATH 中。结果按 App 生命周期缓存。
final class CLIPresence {
    static let shared = CLIPresence()
    private let queue = DispatchQueue(label: "snaplauncher.clipresence")
    private var cache: [AIAgent: Bool] = [:]

    private init() {}

    func isInstalled(_ agent: AIAgent) -> Bool {
        if let cached = queue.sync(execute: { cache[agent] }) {
            return cached
        }
        let installed = probe(agent.binary)
        queue.sync { cache[agent] = installed }
        return installed
    }

    func invalidate() {
        queue.sync { cache.removeAll() }
    }

    private func probe(_ binary: String) -> Bool {
        let task = Process()
        task.launchPath = "/bin/zsh"
        task.arguments = ["-ilc", "command -v \(binary) >/dev/null 2>&1"]
        let null = Pipe()
        task.standardOutput = null
        task.standardError = null
        do {
            try task.run()
            task.waitUntilExit()
            return task.terminationStatus == 0
        } catch {
            return false
        }
    }
}
