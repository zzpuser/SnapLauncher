import Foundation
import os

struct PIDRecord: Codable {
    let projectID: UUID
    let pid: Int32
    let startedAt: Date
    var port: Int?
    /// 进程实际启动时间（sysctl 取的 p_starttime，转 Unix 时间戳）。
    /// Optional：旧版 runtime-pids.json 无此字段也能解码。用于恢复时甄别 PID 复用。
    var startTime: TimeInterval?
}

@MainActor
final class PIDRegistry {
    static let shared = PIDRegistry()

    private static let logger = Logger(subsystem: "SnapLauncher", category: "PIDRegistry")
    private let url: URL
    private var records: [UUID: PIDRecord] = [:]

    init(url: URL? = nil) {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("SnapLauncher", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        self.url = url ?? dir.appendingPathComponent("runtime-pids.json")
        load()
    }

    func record(pid: Int32, for projectID: UUID) {
        let startTime = ProcessUtility.startTime(of: pid)
        records[projectID] = PIDRecord(projectID: projectID, pid: pid, startedAt: Date(), port: nil, startTime: startTime)
        save()
    }

    func clear(projectID: UUID) {
        records.removeValue(forKey: projectID)
        save()
    }

    func recordedPID(for projectID: UUID) -> Int32? {
        records[projectID]?.pid
    }

    func updatePort(_ port: Int, for projectID: UUID) {
        guard var rec = records[projectID] else { return }
        rec.port = port
        records[projectID] = rec
        save()
    }

    func allRecords() -> [PIDRecord] { Array(records.values) }

    private func load() {
        do {
            let data = try Data(contentsOf: url)
            let arr = try JSONDecoder().decode([PIDRecord].self, from: data)
            for r in arr { records[r.projectID] = r }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // 首次启动尚无文件，属正常情况。
        } catch {
            Self.logger.error("PIDRegistry 读取失败：\(error.localizedDescription, privacy: .public)")
        }
    }

    private func save() {
        let arr = Array(records.values)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try encoder.encode(arr)
            try data.write(to: url, options: .atomic)
        } catch {
            Self.logger.error("PIDRegistry 写入失败：\(error.localizedDescription, privacy: .public)")
        }
    }
}

enum ProcessUtility {
    static func isAlive(pid: Int32) -> Bool {
        if kill(pid, 0) == 0 { return true }
        // EPERM：进程存在但无权发信号，仍视为存活。
        return errno == EPERM
    }

    /// 进程组是否还有可发信号的成员（leader 可能已退出但子进程仍在跑）。
    /// kill(-pgid, 0) == 0 表示组内至少有一个成员；EPERM 同样意味着成员存在。
    static func groupAlive(pgid: Int32) -> Bool {
        if kill(-pgid, 0) == 0 { return true }
        return errno == EPERM
    }

    /// 用 sysctl 取进程实际启动时间（p_starttime），纯 syscall 无子进程开销。
    /// 进程不存在或取不到时返回 nil。
    static func startTime(of pid: Int32) -> TimeInterval? {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        let ret = mib.withUnsafeMutableBufferPointer { ptr in
            sysctl(ptr.baseAddress, u_int(ptr.count), &info, &size, nil, 0)
        }
        // 进程不存在时 sysctl 返回 0 但 size 置 0。
        guard ret == 0, size > 0 else { return nil }
        let tv = info.kp_proc.p_starttime
        guard tv.tv_sec != 0 || tv.tv_usec != 0 else { return nil }
        return TimeInterval(tv.tv_sec) + TimeInterval(tv.tv_usec) / 1_000_000
    }

    @discardableResult
    static func terminateGroup(pid: Int32, signal: Int32) -> Int32 {
        kill(-pid, signal)
    }

    @discardableResult
    static func terminate(pid: Int32, signal: Int32) -> Int32 {
        kill(pid, signal)
    }
}
