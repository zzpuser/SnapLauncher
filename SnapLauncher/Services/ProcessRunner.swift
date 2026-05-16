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

    init(project: Project) {
        self.project = project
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
            if data.isEmpty { return }
            guard let text = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor [weak self] in
                RuntimeStore.shared.appendStdout(text, for: projectID)
                self?.checkForPort(in: text, projectID: projectID, autoOpen: autoOpen)
            }
        }

        errPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { return }
            guard let text = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor [weak self] in
                RuntimeStore.shared.appendStderr(text, for: projectID)
                self?.checkForPort(in: text, projectID: projectID, autoOpen: autoOpen)
            }
        }

        proc.terminationHandler = { p in
            let status = p.terminationStatus
            let reason = p.terminationReason
            Task { @MainActor in
                let store = RuntimeStore.shared
                store.appendMeta("进程已退出，状态码 \(status)", for: projectID)
                if status == 0 || reason == .uncaughtSignal {
                    store.setStatus(.stopped, for: projectID)
                } else {
                    store.setStatus(.failed(reason: "退出码 \(status)"), for: projectID)
                }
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
    }

    func stop(grace: TimeInterval = 8.0) async {
        guard let proc = process, proc.isRunning else { return }
        let pgid = pid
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
    }

    private func checkForPort(in text: String, projectID: Project.ID, autoOpen: Bool) {
        guard foundPort == nil else { return }
        guard let port = portSniffer.firstPort(in: text) else { return }
        foundPort = port
        RuntimeStore.shared.setStatus(.running(port: port), for: projectID)
        RuntimeStore.shared.appendMeta("识别到端口 \(port)", for: projectID)
        if autoOpen, let url = URL(string: "http://localhost:\(port)") {
            NSWorkspace.shared.open(url)
        }
    }
}
