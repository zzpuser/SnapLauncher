import Foundation
import AppKit

@MainActor
enum LaunchService {
    static func startProject(_ project: Project) {
        let store = RuntimeStore.shared
        let command = effectiveCommand(for: project)
        guard !command.isEmpty else {
            store.setStatus(.failed(reason: "未配置命令"), for: project.id)
            store.appendMeta("无法启动：未设置启动命令。", for: project.id)
            return
        }

        store.resetLogs(for: project.id)
        store.setStatus(.starting, for: project.id)

        if !NextLockGuard.clearIfNeeded(at: project.path) {
            store.appendMeta("已取消启动：Next.js 锁文件未清除。", for: project.id)
            store.setStatus(.stopped, for: project.id)
            return
        }

        let runner = ProcessRunner(project: project)
        store.registerRunner(runner, for: project.id)
        do {
            try runner.start(command: command)
        } catch {
            store.setStatus(.failed(reason: error.localizedDescription), for: project.id)
            store.appendMeta("启动失败：\(error.localizedDescription)", for: project.id)
            store.clearRunner(for: project.id)
        }
    }

    static func stopProject(_ project: Project) async {
        let store = RuntimeStore.shared
        guard let runner = store.runner(for: project.id) else { return }
        store.setStatus(.starting, for: project.id)
        await runner.stop()
        store.clearRunner(for: project.id)
        store.setStatus(.stopped, for: project.id)
    }

    static func restartProject(_ project: Project) async {
        let store = RuntimeStore.shared
        await stopProject(project)
        let portCandidate = project.manualPort ?? store.lastKnownPort(for: project.id)
        if let port = portCandidate {
            let ok = PortReclaimer.reclaim(port: port, projectName: project.name)
            if !ok {
                store.appendMeta("已取消重启：端口 \(port) 仍被占用。", for: project.id)
                store.setStatus(.stopped, for: project.id)
                return
            }
        }
        startProject(project)
    }

    static func effectiveCommand(for project: Project) -> String {
        if let custom = project.customCommand, !custom.trimmingCharacters(in: .whitespaces).isEmpty {
            return custom
        }
        return CommandInferer().infer(at: project.path).command
    }
}
