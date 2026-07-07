import Foundation
import AppKit

@MainActor
final class ProcessRunner {
    let project: Project
    private(set) var pid: Int32 = 0
    private var process: Process?
    private var stdoutPipe: Pipe?
    private var stderrPipe: Pipe?
    private let portSniffer = PortSniffer()
    private var foundPort: Int?
    /// 当前记录的端口是否来自兜底（manualPort）。为真时，若之后嗅探到真实端口仍可覆盖。
    private var portIsFallback = false
    /// stop() 主动停止标志：用于区分主动 SIGTERM 与进程真崩溃。
    private var isStopping = false
    /// 兜底端口延时任务。
    private var fallbackTask: Task<Void, Never>?
    /// 外部（接管的孤儿）进程存活轮询任务：仅在 leader 已退出、无法挂 DispatchSource 时使用。
    private var externalMonitorTask: Task<Void, Never>?
    /// 外部进程退出事件源：进程退出瞬间收到事件，替代轮询。
    private var externalExitSource: DispatchSourceProcess?
    /// 外部进程端口反查重试任务。
    private var externalPortTask: Task<Void, Never>?
    /// 接管时 leader 是否已退出（组内仅剩子进程存活）。
    private var externalLeaderExited = false
    /// 两条管道各自维护的 UTF-8 尾部残留，避免跨 chunk 边界丢字符。
    private var stdoutResidual = Data()
    private var stderrResidual = Data()

    init(project: Project) {
        self.project = project
    }

    /// 用于 App 启动时恢复上次的孤儿进程：只持有 pid + 已知 port，没有 Process / Pipe。
    init(externalProject project: Project, pid: Int32, port: Int?, leaderExited: Bool = false) {
        self.project = project
        self.pid = pid
        self.foundPort = port
        self.externalLeaderExited = leaderExited
        startExternalMonitor()
        startExternalPortLookup()
    }

    func start(command: String) throws {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: ShellEnv.shellPath)
        proc.arguments = ShellEnv.arguments(for: command)
        proc.currentDirectoryURL = project.path

        if let envFile = project.envFile {
            let envURL = project.path.appendingPathComponent(envFile)
            if let dict = ShellEnv.dotenvDictionary(at: envURL) {
                var env = ProcessInfo.processInfo.environment
                for (k, v) in dict { env[k] = v }
                proc.environment = env
            }
        }

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        self.stdoutPipe = outPipe
        self.stderrPipe = errPipe

        let projectID = project.id
        let autoOpen = project.autoOpenBrowser

        outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                let text = self.decode(&self.stdoutResidual, appending: data)
                guard !text.isEmpty else { return }
                RuntimeStore.shared.appendStdout(text, for: projectID)
                self.checkForPort(in: text, projectID: projectID, autoOpen: autoOpen)
            }
        }

        errPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                let text = self.decode(&self.stderrResidual, appending: data)
                guard !text.isEmpty else { return }
                RuntimeStore.shared.appendStderr(text, for: projectID)
                self.checkForPort(in: text, projectID: projectID, autoOpen: autoOpen)
            }
        }

        proc.terminationHandler = { [weak self] p in
            let status = p.terminationStatus
            let reason = p.terminationReason
            Task { @MainActor in
                let store = RuntimeStore.shared
                store.appendMeta("进程已退出，状态码 \(status)", for: projectID)
                if status == 0 {
                    store.setStatus(.stopped, for: projectID)
                } else if reason == .uncaughtSignal {
                    if self?.isStopping == true {
                        store.setStatus(.stopped, for: projectID)
                    } else {
                        store.setStatus(.failed(reason: "信号退出"), for: projectID)
                    }
                } else {
                    store.setStatus(.failed(reason: "退出码 \(status)"), for: projectID)
                }
                self?.cancelFallbackTask()
                store.clearRunner(for: projectID)
                PIDRegistry.shared.clear(projectID: projectID)
            }
        }

        try proc.run()
        self.process = proc
        self.pid = proc.processIdentifier
        _ = setpgid(pid, pid)
        PIDRegistry.shared.record(pid: pid, for: project.id)
        RuntimeStore.shared.appendMeta("已启动：\(command)（pid \(pid)）", for: project.id)
        scheduleFallbackPort(projectID: projectID, autoOpen: autoOpen)
    }

    func stop(grace: TimeInterval = 8.0) async {
        isStopping = true
        cancelFallbackTask()
        let pgid = pid
        if let proc = process {
            guard proc.isRunning else { return }
            RuntimeStore.shared.appendMeta("发送 SIGTERM → \(pgid)", for: project.id)
            ProcessUtility.terminateGroup(pid: pgid, signal: SIGTERM)
            let deadline = Date().addingTimeInterval(grace)
            while proc.isRunning && Date() < deadline {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            if proc.isRunning {
                RuntimeStore.shared.appendMeta("发送 SIGKILL → \(pgid)", for: project.id)
                ProcessUtility.terminateGroup(pid: pgid, signal: SIGKILL)
            }
        } else {
            // External runner：无 Process 对象，按整个进程组存活判断（leader 可能已退出）。
            guard pgid > 0, ProcessUtility.groupAlive(pgid: pgid) else {
                cancelExternalMonitor()
                cancelExternalPortLookup()
                PIDRegistry.shared.clear(projectID: project.id)
                return
            }
            RuntimeStore.shared.appendMeta("发送 SIGTERM → \(pgid)（外部进程）", for: project.id)
            ProcessUtility.terminateGroup(pid: pgid, signal: SIGTERM)
            let deadline = Date().addingTimeInterval(grace)
            while ProcessUtility.groupAlive(pgid: pgid) && Date() < deadline {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            if ProcessUtility.groupAlive(pgid: pgid) {
                RuntimeStore.shared.appendMeta("发送 SIGKILL → \(pgid)（外部进程）", for: project.id)
                ProcessUtility.terminateGroup(pid: pgid, signal: SIGKILL)
            }
            cancelExternalMonitor()
            cancelExternalPortLookup()
            PIDRegistry.shared.clear(projectID: project.id)
        }
    }

    private func checkForPort(in text: String, projectID: Project.ID, autoOpen: Bool) {
        // 已经拿到真实（非兜底）端口，不再改动。
        if foundPort != nil && !portIsFallback { return }
        guard let sniffed = portSniffer.firstPort(in: text) else { return }
        let previousPort = foundPort
        let wasFallback = portIsFallback
        foundPort = sniffed
        portIsFallback = false
        cancelFallbackTask()
        RuntimeStore.shared.setStatus(.running(port: sniffed), for: projectID)
        RuntimeStore.shared.appendMeta("识别到端口 \(sniffed)", for: projectID)
        PIDRegistry.shared.updatePort(sniffed, for: projectID)
        // 首次识别，或此前用的是不同的兜底端口，才打开浏览器，避免重复弹窗。
        if autoOpen, previousPort == nil || (wasFallback && previousPort != sniffed),
           let url = URL(string: "http://localhost:\(sniffed)") {
            NSWorkspace.shared.open(url)
        }
    }

    /// 进程启动后若一段时间仍未嗅探到端口且已设置兜底端口，则改用兜底端口。
    private func scheduleFallbackPort(projectID: Project.ID, autoOpen: Bool) {
        guard let manual = project.manualPort else { return }
        fallbackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard let self, !Task.isCancelled else { return }
            guard self.foundPort == nil else { return }
            guard self.process?.isRunning ?? false else { return }
            self.foundPort = manual
            self.portIsFallback = true
            let store = RuntimeStore.shared
            store.setStatus(.running(port: manual), for: projectID)
            store.appendMeta("未从日志识别到端口，使用兜底端口 \(manual)", for: projectID)
            PIDRegistry.shared.updatePort(manual, for: projectID)
            if autoOpen, let url = URL(string: "http://localhost:\(manual)") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private func cancelFallbackTask() {
        fallbackTask?.cancel()
        fallbackTask = nil
    }

    /// 只对外部（接管的孤儿）runner 生效：用 DispatchSource 事件监听进程退出。
    /// leader 已退出时无法挂事件源，退回组存活轮询。
    private func startExternalMonitor() {
        guard pid > 0 else { return }

        // leader 已死、组内仅剩子进程：事件源挂不上 leader，改用组存活轮询。
        if externalLeaderExited {
            startExternalGroupPolling()
            return
        }

        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.handleExternalLeaderExit()
            }
        }
        externalExitSource = source
        source.activate()

        // 竞态：activate 之前进程可能已经退出，事件不会补发，主动补一次检查。
        if !ProcessUtility.isAlive(pid: pid) {
            handleExternalLeaderExit()
        }
    }

    /// leader 退出事件：若组内仍有子进程存活则不算停止，退回组轮询继续监控。
    private func handleExternalLeaderExit() {
        if ProcessUtility.groupAlive(pgid: pid) {
            externalLeaderExited = true
            cancelExternalExitSource()
            RuntimeStore.shared.appendMeta("进程组 leader 已退出，仍有子进程存活，继续监控。", for: project.id)
            startExternalGroupPolling()
            return
        }
        finishExternalExit()
    }

    /// 组存活轮询：leader 不可用时的兜底，直到整个进程组消失。
    private func startExternalGroupPolling() {
        let watchedPID = pid
        externalMonitorTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if Task.isCancelled { return }
                guard let self else { return }
                guard watchedPID > 0, !ProcessUtility.groupAlive(pgid: watchedPID) else { continue }
                self.finishExternalExit()
                return
            }
        }
    }

    /// 外部进程组彻底退出后的统一清理。
    private func finishExternalExit() {
        let store = RuntimeStore.shared
        store.appendMeta("外部进程已退出", for: project.id)
        store.setStatus(.stopped, for: project.id)
        store.clearRunner(for: project.id)
        PIDRegistry.shared.clear(projectID: project.id)
        cancelExternalMonitor()
        cancelExternalPortLookup()
    }

    /// 接管孤儿进程时端口尚未反查到：后台每 2 秒重查一次，查到即更新，最多 15 次后放弃。
    /// PortLookup 会同步 spawn pgrep/lsof，放 Task.detached 里跑，避免阻塞主线程。
    private func startExternalPortLookup() {
        guard foundPort == nil else { return }
        let projectID = project.id
        let leaderPID = pid
        externalPortTask = Task { @MainActor [weak self] in
            for attempt in 0..<15 {
                if Task.isCancelled { return }
                guard let self, self.foundPort == nil else { return }
                let port = await Task.detached {
                    PortLookup.primaryListeningPort(forProcessGroup: leaderPID)
                }.value
                if Task.isCancelled { return }
                guard self.foundPort == nil else { return }
                if let port {
                    self.foundPort = port
                    let store = RuntimeStore.shared
                    store.setStatus(.running(port: port), for: projectID)
                    store.appendMeta("已反查到端口 \(port)", for: projectID)
                    PIDRegistry.shared.updatePort(port, for: projectID)
                    self.externalPortTask = nil
                    return
                }
                if attempt < 14 {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                }
            }
            self?.externalPortTask = nil
        }
    }

    private func cancelExternalMonitor() {
        externalMonitorTask?.cancel()
        externalMonitorTask = nil
        cancelExternalExitSource()
    }

    private func cancelExternalExitSource() {
        externalExitSource?.cancel()
        externalExitSource = nil
    }

    private func cancelExternalPortLookup() {
        externalPortTask?.cancel()
        externalPortTask = nil
    }

    /// 把新数据拼到残留尾部后解码为 UTF-8；不完整的尾部字节留到下一块。
    private func decode(_ residual: inout Data, appending new: Data) -> String {
        var combined = residual
        combined.append(new)
        if let text = String(data: combined, encoding: .utf8) {
            residual = Data()
            return text
        }
        // 从尾部回退最多 3 字节，寻找可解码的前缀，剩余不完整字节留到下一块。
        var splitIndex = combined.count
        while splitIndex > 0 && combined.count - splitIndex < 4 {
            splitIndex -= 1
            if let text = String(data: combined[..<splitIndex], encoding: .utf8) {
                residual = Data(combined[splitIndex...])
                return text
            }
        }
        // 确实不是合法 UTF-8：有损解码并清空残留，避免无限增长。
        residual = Data()
        return String(decoding: combined, as: UTF8.self)
    }
}
