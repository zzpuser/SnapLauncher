import XCTest

@MainActor
final class RuntimeStorePortPersistenceTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suiteName = "RuntimeStoreTests"

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testRunningPortPersistsAcrossInstances() {
        let projectID = UUID()
        let store = RuntimeStore(defaults: defaults)
        store.setStatus(.running(port: 8787), for: projectID)
        XCTAssertEqual(store.lastKnownPort(for: projectID), 8787)

        // 新实例（模拟 App 重启）应能读回持久化的端口。
        let reloaded = RuntimeStore(defaults: defaults)
        XCTAssertEqual(reloaded.lastKnownPort(for: projectID), 8787)
    }

    func testPortWithoutValueDoesNotPersist() {
        let projectID = UUID()
        let store = RuntimeStore(defaults: defaults)
        store.setStatus(.running(port: nil), for: projectID)
        XCTAssertNil(store.lastKnownPort(for: projectID))

        let reloaded = RuntimeStore(defaults: defaults)
        XCTAssertNil(reloaded.lastKnownPort(for: projectID))
    }

    func testForgetLastKnownPortRemovesPersistedEntry() {
        let projectID = UUID()
        let store = RuntimeStore(defaults: defaults)
        store.setStatus(.running(port: 3000), for: projectID)
        store.forgetLastKnownPort(for: projectID)
        XCTAssertNil(store.lastKnownPort(for: projectID))

        let reloaded = RuntimeStore(defaults: defaults)
        XCTAssertNil(reloaded.lastKnownPort(for: projectID))
    }

    func testCorruptDefaultsEntryIsIgnored() {
        defaults.set(["not-a-uuid": 1234], forKey: "lastKnownPorts")
        let store = RuntimeStore(defaults: defaults)
        XCTAssertNil(store.lastKnownPort(for: UUID()))
    }
}
