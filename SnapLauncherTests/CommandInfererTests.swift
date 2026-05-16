import XCTest

final class CommandInfererTests: XCTestCase {
    func testNextJSWithPnpmLock() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/proj")
        fs.add(at: root.appendingPathComponent("package.json"), json: [
            "scripts": ["dev": "next dev"],
            "dependencies": ["next": "14.0.0"]
        ])
        fs.add(at: root.appendingPathComponent("pnpm-lock.yaml"), text: "lockfile")

        let inferred = CommandInferer(fileSystem: fs).infer(at: root)
        XCTAssertEqual(inferred.command, "pnpm run dev")
        XCTAssertEqual(inferred.kind, .nextjs)
    }

    func testViteFallsBackToPnpmWithoutLockfile() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/v")
        fs.add(at: root.appendingPathComponent("package.json"), json: [
            "scripts": ["dev": "vite"],
            "devDependencies": ["vite": "5.0.0"]
        ])
        let inferred = CommandInferer(fileSystem: fs).infer(at: root)
        XCTAssertEqual(inferred.command, "pnpm run dev")
        XCTAssertEqual(inferred.kind, .vite)
    }

    func testYarnLockUsesYarn() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/y")
        fs.add(at: root.appendingPathComponent("package.json"), json: [
            "scripts": ["dev": "next"],
            "dependencies": ["next": "14"]
        ])
        fs.add(at: root.appendingPathComponent("yarn.lock"), text: "yarn")
        let inferred = CommandInferer(fileSystem: fs).infer(at: root)
        XCTAssertEqual(inferred.command, "yarn run dev")
    }

    func testStreamlitDetected() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/s")
        fs.add(at: root.appendingPathComponent("pyproject.toml"), text: """
            [project]
            dependencies = ["streamlit>=1.0"]
            """)
        fs.add(at: root.appendingPathComponent("streamlit_app.py"), text: "import streamlit")
        let inferred = CommandInferer(fileSystem: fs).infer(at: root)
        XCTAssertEqual(inferred.command, "uv run streamlit run streamlit_app.py")
        XCTAssertEqual(inferred.kind, .streamlit)
    }

    func testFastAPIDetected() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/f")
        fs.add(at: root.appendingPathComponent("pyproject.toml"), text: """
            dependencies = ["fastapi", "uvicorn"]
            """)
        fs.add(at: root.appendingPathComponent("main.py"), text: "from fastapi import FastAPI")
        let inferred = CommandInferer(fileSystem: fs).infer(at: root)
        XCTAssertEqual(inferred.command, "uv run uvicorn main:app --reload")
        XCTAssertEqual(inferred.kind, .fastapi)
    }

    func testFlaskDetected() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/fl")
        fs.add(at: root.appendingPathComponent("pyproject.toml"), text: "dependencies = [\"flask\"]")
        fs.add(at: root.appendingPathComponent("app.py"), text: "from flask import Flask")
        let inferred = CommandInferer(fileSystem: fs).infer(at: root)
        XCTAssertEqual(inferred.command, "uv run flask --app app run --debug")
    }

    func testDjangoDetected() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/dj")
        fs.add(at: root.appendingPathComponent("pyproject.toml"), text: "dependencies = [\"django\"]")
        let inferred = CommandInferer(fileSystem: fs).infer(at: root)
        XCTAssertEqual(inferred.command, "uv run python manage.py runserver")
    }

    func testUnknownProjectReturnsEmptyCommand() {
        let fs = MockFS()
        let inferred = CommandInferer(fileSystem: fs).infer(at: URL(fileURLWithPath: "/empty"))
        XCTAssertEqual(inferred.command, "")
        XCTAssertEqual(inferred.kind, .unknown)
    }

    func testRequirementsWithoutPyproject() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/r")
        fs.add(at: root.appendingPathComponent("requirements.txt"), text: "streamlit==1.0")
        fs.add(at: root.appendingPathComponent("app.py"), text: "import streamlit")
        let inferred = CommandInferer(fileSystem: fs).infer(at: root)
        XCTAssertEqual(inferred.command, "streamlit run app.py")
        XCTAssertTrue(inferred.notes.contains(where: { $0.contains("uv init") }))
    }

    func testBunWithBunLockOverridesPnpm() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/b")
        fs.add(at: root.appendingPathComponent("package.json"), json: [
            "scripts": ["dev": "vite"],
            "devDependencies": ["vite": "5.0.0"]
        ])
        fs.add(at: root.appendingPathComponent("bun.lock"), text: "")
        fs.add(at: root.appendingPathComponent("pnpm-lock.yaml"), text: "")
        let inferred = CommandInferer(fileSystem: fs).infer(at: root)
        XCTAssertEqual(inferred.command, "bun run dev")
        XCTAssertEqual(inferred.kind, .bun)
    }

    func testDenoTaskDev() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/d")
        fs.add(at: root.appendingPathComponent("deno.json"), text: """
            {
              // run with deno
              "tasks": {
                "dev": "deno run --watch main.ts",
                "build": "deno run -A scripts/build.ts"
              }
            }
            """)
        let inferred = CommandInferer(fileSystem: fs).infer(at: root)
        XCTAssertEqual(inferred.command, "deno task dev")
        XCTAssertEqual(inferred.kind, .deno)
    }

    func testGoWithAirToml() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/g")
        fs.add(at: root.appendingPathComponent("go.mod"), text: "module foo\n")
        fs.add(at: root.appendingPathComponent(".air.toml"), text: "")
        let inferred = CommandInferer(fileSystem: fs).infer(at: root)
        XCTAssertEqual(inferred.command, "air")
        XCTAssertEqual(inferred.kind, .go)
    }

    func testGoWithoutAirFallsBackToGoRun() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/g2")
        fs.add(at: root.appendingPathComponent("go.mod"), text: "module bar\n")
        fs.add(at: root.appendingPathComponent("main.go"), text: "package main\nfunc main(){}")
        let inferred = CommandInferer(fileSystem: fs).infer(at: root)
        XCTAssertEqual(inferred.command, "go run .")
        XCTAssertEqual(inferred.kind, .go)
    }

    func testDockerCompose() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/c")
        fs.add(at: root.appendingPathComponent("compose.yaml"), text: "services: {}\n")
        let inferred = CommandInferer(fileSystem: fs).infer(at: root)
        XCTAssertEqual(inferred.command, "docker compose -f compose.yaml up")
        XCTAssertEqual(inferred.kind, .dockerCompose)
    }
}

final class MockFS: FileSystemReader {
    private var files: [URL: Data] = [:]

    func add(at url: URL, text: String) {
        files[url] = text.data(using: .utf8) ?? Data()
    }

    func add(at url: URL, json: Any) {
        files[url] = try? JSONSerialization.data(withJSONObject: json)
    }

    func fileExists(at url: URL) -> Bool {
        files[url] != nil
    }

    func read(at url: URL) -> Data? {
        files[url]
    }
}
