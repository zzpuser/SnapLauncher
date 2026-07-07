import Foundation
import Observation
import os

@MainActor
@Observable
final class ProjectStore {
    static let shared = ProjectStore()

    private static let logger = Logger(subsystem: "SnapLauncher", category: "ProjectStore")
    private(set) var projects: [Project] = []
    private let storeURL: URL

    init(storeURL: URL? = nil) {
        self.storeURL = storeURL ?? Self.defaultStoreURL()
        load()
    }

    static func defaultStoreURL() -> URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("SnapLauncher", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("projects.json")
    }

    func project(with id: Project.ID) -> Project? {
        projects.first { $0.id == id }
    }

    func add(_ project: Project) {
        var p = project
        p.sortOrder = (projects.map(\.sortOrder).max() ?? 0) + 1
        projects.append(p)
        save()
    }

    func update(_ project: Project) {
        guard let idx = projects.firstIndex(where: { $0.id == project.id }) else { return }
        projects[idx] = project
        save()
    }

    func remove(_ projectID: Project.ID) {
        projects.removeAll { $0.id == projectID }
        save()
    }

    func move(from source: IndexSet, to destination: Int) {
        projects.move(fromOffsets: source, toOffset: destination)
        for (i, var p) in projects.enumerated() {
            p.sortOrder = i
            projects[i] = p
        }
        save()
    }

    private func load() {
        do {
            let data = try Data(contentsOf: storeURL)
            let arr = try JSONDecoder().decode([Project].self, from: data)
            projects = arr.sorted { $0.sortOrder < $1.sortOrder }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // 首次启动尚无文件，属正常情况。
        } catch {
            Self.logger.error("ProjectStore 读取失败：\(error.localizedDescription, privacy: .public)")
        }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try encoder.encode(projects)
            try data.write(to: storeURL, options: .atomic)
        } catch {
            Self.logger.error("ProjectStore 写入失败：\(error.localizedDescription, privacy: .public)")
        }
    }
}
