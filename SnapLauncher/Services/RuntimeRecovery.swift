import Foundation

@MainActor
enum RuntimeRecovery {
    /// App 启动时调一次。把 PIDRegistry 中仍存活的孤儿进程接管成 ExternalRunner，挂到 RuntimeStore。
    static func recoverOnLaunch() {
        recoverOnLaunch(projectStore: .shared, runtimeStore: .shared, registry: .shared)
    }

    static func recoverOnLaunch(projectStore: ProjectStore,
                                runtimeStore: RuntimeStore,
                                registry: PIDRegistry) {
        let projectsByID = Dictionary(uniqueKeysWithValues:
            projectStore.projects.map { ($0.id, $0) }
        )

        for rec in registry.allRecords() {
            let leaderAlive = ProcessUtility.isAlive(pid: rec.pid)
            let groupAlive = ProcessUtility.groupAlive(pgid: rec.pid)

            // 整个进程组都没了 → 只清记录。
            guard groupAlive else {
                registry.clear(projectID: rec.projectID)
                continue
            }

            // leader 存活时做 PID 复用校验：比对不上、记录里没有启动时间、或当前取不到，
            // 都视为疑似 PID 复用 → 只清记录，不接管、不发任何信号。
            // leader 已死但组还在时无从校验（启动时间是 leader 的），交由下方分支处理。
            if leaderAlive && !startTimeMatches(rec) {
                registry.clear(projectID: rec.projectID)
                continue
            }

            guard let project = projectsByID[rec.projectID] else {
                // 项目已被删除：只有校验通过（leader 存活且启动时间吻合）才 SIGTERM，
                // 否则（leader 已死无法校验）只清记录，避免误杀无辜进程。
                if leaderAlive {
                    ProcessUtility.terminateGroup(pid: rec.pid, signal: SIGTERM)
                }
                registry.clear(projectID: rec.projectID)
                continue
            }

            // 端口反查（pgrep + lsof）会同步 spawn，挪到外部 runner 的后台任务里重试，
            // 避免冷启动被 lsof 卡住；这里先用 rec.port 兜底。
            let leaderExited = !leaderAlive
            let runner = ProcessRunner(externalProject: project, pid: rec.pid, port: rec.port, leaderExited: leaderExited)
            runtimeStore.registerRunner(runner, for: project.id)
            runtimeStore.setStatus(.running(port: rec.port), for: project.id)
            if leaderExited {
                runtimeStore.appendMeta(
                    "进程组 leader 已退出，仅接管存活的子进程（pid \(rec.pid)）。",
                    for: project.id
                )
            }
            let portTip = rec.port.map { "，端口 \($0)" } ?? ""
            runtimeStore.appendMeta(
                "已接管上次会话的进程（pid \(rec.pid)\(portTip)）。日志流已断开，重启该项目可恢复完整日志。",
                for: project.id
            )
        }
    }

    /// 重新取该 pid 的当前启动时间，与记录比对（容差 ≤1 秒，timeval 精度问题）。
    /// 记录无启动时间、当前取不到、或对不上均返回 false。
    private static func startTimeMatches(_ rec: PIDRecord) -> Bool {
        guard let recorded = rec.startTime,
              let current = ProcessUtility.startTime(of: rec.pid) else { return false }
        return abs(current - recorded) <= 1.0
    }
}
