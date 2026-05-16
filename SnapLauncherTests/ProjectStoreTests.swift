import XCTest

@MainActor
final class ProjectStoreTests: XCTestCase {
    private var tempURL: URL!

    override func setUp() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("snaplauncher-tests-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        tempURL = dir.appendingPathComponent("projects.json")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent())
    }

    func testRoundTrip() {
        let store = ProjectStore(storeURL: tempURL)
        store.add(Project(name: "alpha", path: URL(fileURLWithPath: "/tmp/a"), customCommand: "pnpm run dev"))
        store.add(Project(name: "beta", path: URL(fileURLWithPath: "/tmp/b")))
        XCTAssertEqual(store.projects.count, 2)

        let reloaded = ProjectStore(storeURL: tempURL)
        XCTAssertEqual(reloaded.projects.count, 2)
        XCTAssertEqual(reloaded.projects.first?.name, "alpha")
        XCTAssertEqual(reloaded.projects.first?.customCommand, "pnpm run dev")
    }

    func testUpdateAndRemove() {
        let store = ProjectStore(storeURL: tempURL)
        let project = Project(name: "x", path: URL(fileURLWithPath: "/tmp/x"))
        store.add(project)
        var modified = store.projects[0]
        modified.name = "renamed"
        store.update(modified)
        XCTAssertEqual(store.projects[0].name, "renamed")

        store.remove(modified.id)
        XCTAssertTrue(store.projects.isEmpty)
    }
}
