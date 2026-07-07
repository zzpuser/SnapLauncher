import Foundation
import Observation
import AppKit

@MainActor
@Observable
final class RuntimeStore {
    static let shared = RuntimeStore()

    private(set) var statuses: [Project.ID: ProjectStatus] = [:]
    private(set) var logs: [Project.ID: RingBuffer<LogLine>] = [:]
    private var runners: [Project.ID: ProcessRunner] = [:]
    /// 各项目上次识别到的端口。持久化到 UserDefaults，App 重启后冷启动预检仍有候选端口。
    private var lastKnownPorts: [Project.ID: Int] = [:]
    private let defaults: UserDefaults
    private static let lastKnownPortsKey = "lastKnownPorts"

    private let logCapacity = 10_000
    private var nextLogID: UInt64 = 0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let raw = defaults.dictionary(forKey: Self.lastKnownPortsKey) as? [String: Int] {
            for (key, port) in raw {
                if let id = UUID(uuidString: key) { lastKnownPorts[id] = port }
            }
        }
    }

    var hasAnyRunning: Bool {
        statuses.values.contains { $0.isActive }
    }

    func status(of projectID: Project.ID) -> ProjectStatus {
        statuses[projectID] ?? .stopped
    }

    func logs(for projectID: Project.ID) -> [LogLine] {
        logs[projectID]?.items ?? []
    }

    func lastKnownPort(for projectID: Project.ID) -> Int? {
        lastKnownPorts[projectID]
    }

    func runner(for projectID: Project.ID) -> ProcessRunner? {
        runners[projectID]
    }

    @discardableResult
    func registerRunner(_ runner: ProcessRunner, for projectID: Project.ID) -> ProcessRunner {
        runners[projectID] = runner
        return runner
    }

    func clearRunner(for projectID: Project.ID) {
        runners.removeValue(forKey: projectID)
    }

    func setStatus(_ status: ProjectStatus, for projectID: Project.ID) {
        statuses[projectID] = status
        if case .running(let port?) = status, lastKnownPorts[projectID] != port {
            lastKnownPorts[projectID] = port
            persistLastKnownPorts()
        }
    }

    /// 项目被移除时一并清掉端口记录，避免 UserDefaults 里残留。
    func forgetLastKnownPort(for projectID: Project.ID) {
        guard lastKnownPorts.removeValue(forKey: projectID) != nil else { return }
        persistLastKnownPorts()
    }

    private func persistLastKnownPorts() {
        let raw = Dictionary(uniqueKeysWithValues: lastKnownPorts.map { ($0.key.uuidString, $0.value) })
        defaults.set(raw, forKey: Self.lastKnownPortsKey)
    }

    func resetLogs(for projectID: Project.ID) {
        logs[projectID] = RingBuffer<LogLine>(capacity: logCapacity)
    }

    func appendMeta(_ text: String, for projectID: Project.ID) {
        appendLine(stream: .meta, text: text, for: projectID)
    }

    func appendStdout(_ text: String, for projectID: Project.ID) {
        for piece in splitLines(text) {
            appendLine(stream: .stdout, text: piece, for: projectID)
        }
    }

    func appendStderr(_ text: String, for projectID: Project.ID) {
        for piece in splitLines(text) {
            appendLine(stream: .stderr, text: piece, for: projectID)
        }
    }

    private func appendLine(stream: LogLine.Stream, text: String, for projectID: Project.ID) {
        if logs[projectID] == nil {
            logs[projectID] = RingBuffer<LogLine>(capacity: logCapacity)
        }
        nextLogID &+= 1
        let line = LogLine(id: nextLogID, timestamp: Date(), stream: stream, text: text)
        logs[projectID]?.append(line)
    }

    private func splitLines(_ raw: String) -> [String] {
        raw.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" })
            .map(String.init)
            .filter { !$0.isEmpty }
    }
}

struct RingBuffer<Element> {
    private(set) var items: [Element] = []
    let capacity: Int

    init(capacity: Int) {
        self.capacity = capacity
        items.reserveCapacity(capacity)
    }

    mutating func append(_ element: Element) {
        items.append(element)
        if items.count > capacity {
            items.removeFirst(items.count - capacity)
        }
    }

    mutating func clear() {
        items.removeAll(keepingCapacity: true)
    }
}
