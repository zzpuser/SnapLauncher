import Foundation
import AppKit

@MainActor
enum LaunchService {
    static func startProject(_ project: Project) {
        let store = RuntimeStore.shared
        // 门闩：已在启动/运行/停止中则忽略，避免并发重复启动。
        guard !store.status(of: project.id).isActive else { return }
        store.resetLogs(for: project.id)
        store.setStatus(.starting, for: project.id)

        // 自定义命令无需推断，直接启动。
        if let custom = project.customCommand, !custom.trimmingCharacters(in: .whitespaces).isEmpty {
            launch(project: project, inferred: InferredCommand(command: custom, kind: .unknown, notes: []))
            return
        }

        // 命令推断可能同步 spawn 登录 shell（秒级耗时），放到后台执行，结果回主线程继续。
        let path = project.path
        let projectID = project.id
        Task { @MainActor in
            let inferred = await Task.detached { CommandInferer().infer(at: path) }.value
            // 推断期间可能已被停止/重启，仅当仍处于本次启动的 .starting 时才继续。
            guard case .starting = RuntimeStore.shared.status(of: projectID) else { return }
            guard let fresh = ProjectStore.shared.project(with: projectID) else { return }
            launch(project: fresh, inferred: inferred)
        }
    }

    private static func launch(project: Project, inferred: InferredCommand) {
        let store = RuntimeStore.shared
        let command = inferred.command
        guard !command.isEmpty else {
            store.setStatus(.failed(reason: "未配置命令"), for: project.id)
            if inferred.notes.isEmpty {
                store.appendMeta("无法启动：未设置启动命令。", for: project.id)
            } else {
                for note in inferred.notes {
                    store.appendMeta(note, for: project.id)
                }
            }
            return
        }

        // 端口预检：兜底端口或上次已知端口被占用时，弹窗让用户决定是否结束占用进程。
        if let port = project.manualPort ?? store.lastKnownPort(for: project.id),
           !PortReclaimer.reclaim(port: port, projectName: project.name) {
            store.appendMeta("已取消启动：端口 \(port) 仍被占用。", for: project.id)
            store.setStatus(.stopped, for: project.id)
            return
        }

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
        store.setStatus(.stopping, for: project.id)
        await runner.stop()
        store.clearRunner(for: project.id)
        store.setStatus(.stopped, for: project.id)
    }

    static func restartProject(_ project: Project) async {
        await stopProject(project)
        // 端口预检已并入 startProject 的启动流程，这里无需重复。
        startProject(project)
    }
}
