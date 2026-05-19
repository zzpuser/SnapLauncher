import Foundation

struct PIDRecord: Codable {
    let projectID: UUID
    let pid: Int32
    let startedAt: Date
    var port: Int?
}

@MainActor
final class PIDRegistry {
    static let shared = PIDRegistry()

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
        records[projectID] = PIDRecord(projectID: projectID, pid: pid, startedAt: Date(), port: nil)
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

    func reapStaleEntries() {
        for (id, rec) in records where !ProcessUtility.isAlive(pid: rec.pid) {
            records.removeValue(forKey: id)
        }
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: url) else { return }
        if let arr = try? JSONDecoder().decode([PIDRecord].self, from: data) {
            for r in arr { records[r.projectID] = r }
        }
    }

    private func save() {
        let arr = Array(records.values)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(arr) {
            try? data.write(to: url, options: .atomic)
        }
    }
}

enum ProcessUtility {
    static func isAlive(pid: Int32) -> Bool {
        kill(pid, 0) == 0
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
