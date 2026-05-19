import Foundation

@MainActor
enum RuntimeRecovery {
    /// App 启动时调一次。把 PIDRegistry 中仍存活的孤儿进程接管成 ExternalRunner，挂到 RuntimeStore。
    static func recoverOnLaunch(projectStore: ProjectStore = .shared,
                                runtimeStore: RuntimeStore = .shared,
                                registry: PIDRegistry = .shared) {
        let projectsByID = Dictionary(uniqueKeysWithValues:
            projectStore.projects.map { ($0.id, $0) }
        )

        for rec in registry.allRecords() {
            let alive = ProcessUtility.isAlive(pid: rec.pid)
            guard alive else {
                registry.clear(projectID: rec.projectID)
                continue
            }
            guard let project = projectsByID[rec.projectID] else {
                // 项目已被删除，但进程仍在跑 → 顺手 SIGTERM，避免无主孤儿
                ProcessUtility.terminateGroup(pid: rec.pid, signal: SIGTERM)
                registry.clear(projectID: rec.projectID)
                continue
            }
            // 实时反查端口：用 pgrep -g + lsof 比依赖 rec.port 更准；
            // rec.port 兜底（lsof 失败 / 服务还没监听）
            let livePort = PortLookup.primaryListeningPort(forProcessGroup: rec.pid)
            let port = livePort ?? rec.port
            if let live = livePort, live != rec.port {
                registry.updatePort(live, for: rec.projectID)
            }
            let runner = ProcessRunner(externalProject: project, pid: rec.pid, port: port)
            runtimeStore.registerRunner(runner, for: project.id)
            runtimeStore.setStatus(.running(port: port), for: project.id)
            let portTip = port.map { "，端口 \($0)" } ?? ""
            runtimeStore.appendMeta(
                "已接管上次会话的进程（pid \(rec.pid)\(portTip)）。日志流已断开，重启该项目可恢复完整日志。",
                for: project.id
            )
        }
    }
}
