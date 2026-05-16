import XCTest

final class CommandInfererRealFSTests: XCTestCase {
    private var tempRoot: URL!

    override func setUp() {
        let fm = FileManager.default
        tempRoot = fm.temporaryDirectory.appendingPathComponent("snaplauncher-realfs-\(UUID().uuidString)")
        try? fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    private func write(_ path: String, _ content: String) {
        let url = tempRoot.appendingPathComponent(path)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? content.write(to: url, atomically: true, encoding: .utf8)
    }

    func testBunFixture() {
        write("package.json", #"{"scripts":{"dev":"vite"}}"#)
        write("bun.lock", "")
        let inferred = CommandInferer().infer(at: tempRoot)
        XCTAssertEqual(inferred.command, "bun run dev")
        XCTAssertEqual(inferred.kind, .bun)
    }

    func testDenoFixture() {
        write("deno.json", """
            {
              "tasks": { "dev": "deno run --watch main.ts" }
            }
            """)
        let inferred = CommandInferer().infer(at: tempRoot)
        XCTAssertEqual(inferred.command, "deno task dev")
        XCTAssertEqual(inferred.kind, .deno)
    }

    func testGoFixture() {
        write("go.mod", "module fixture\n")
        write("main.go", "package main\nfunc main(){}\n")
        let inferred = CommandInferer().infer(at: tempRoot)
        XCTAssertEqual(inferred.command, "go run .")
        XCTAssertEqual(inferred.kind, .go)
    }

    func testComposeFixture() {
        write("compose.yaml", """
            services:
              web:
                image: nginx:alpine
            """)
        let inferred = CommandInferer().infer(at: tempRoot)
        XCTAssertEqual(inferred.command, "docker compose -f compose.yaml up")
        XCTAssertEqual(inferred.kind, .dockerCompose)
    }

    func testNextJSFixture() {
        write("package.json", #"{"scripts":{"dev":"next dev"},"dependencies":{"next":"15"}}"#)
        write("pnpm-lock.yaml", "")
        let inferred = CommandInferer().infer(at: tempRoot)
        XCTAssertEqual(inferred.command, "pnpm run dev")
        XCTAssertEqual(inferred.kind, .nextjs)
    }
}
