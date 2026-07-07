import XCTest

final class CommandInfererTests: XCTestCase {
    func testExecutableBinDevHasHighestPriority() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/dev-entry")
        fs.add(at: root.appendingPathComponent("bin/dev"), text: "#!/bin/zsh\n", executable: true)
        fs.add(at: root.appendingPathComponent("process-compose.yaml"), text: "version: \"0.5\"\n")
        fs.add(at: root.appendingPathComponent("package.json"), json: [
            "scripts": ["dev": "next dev"],
            "dependencies": ["next": "14.0.0"]
        ])

        let inferred = CommandInferer(
            fileSystem: fs,
            toolPresence: MockToolPresence(installed: ["process-compose"])
        ).infer(at: root)

        XCTAssertEqual(inferred.command, "bin/dev")
        XCTAssertEqual(inferred.kind, .devScript)
    }

    func testNonExecutableBinDevWithoutShebangFallsBackToSh() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/dev-entry")
        fs.add(at: root.appendingPathComponent("bin/dev"), text: "echo dev\n")

        let inferred = CommandInferer(fileSystem: fs, toolPresence: MockToolPresence()).infer(at: root)

        XCTAssertEqual(inferred.command, "/bin/sh bin/dev")
        XCTAssertEqual(inferred.kind, .devScript)
        XCTAssertTrue(inferred.notes.contains(where: { $0.contains("不可执行") }))
        XCTAssertTrue(inferred.notes.contains(where: { $0.contains("chmod +x") }))
    }

    func testNonExecutableBinDevWithEnvShebangUsesInterpreterName() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/dev-env")
        fs.add(at: root.appendingPathComponent("bin/dev"), text: "#!/usr/bin/env bash\necho dev\n")

        let inferred = CommandInferer(fileSystem: fs, toolPresence: MockToolPresence()).infer(at: root)

        XCTAssertEqual(inferred.command, "bash bin/dev")
        XCTAssertEqual(inferred.kind, .devScript)
    }

    func testNonExecutableBinDevWithAbsoluteShebangUsesFullPath() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/dev-abs")
        fs.add(at: root.appendingPathComponent("bin/dev"), text: "#!/bin/bash\necho dev\n")

        let inferred = CommandInferer(fileSystem: fs, toolPresence: MockToolPresence()).infer(at: root)

        XCTAssertEqual(inferred.command, "/bin/bash bin/dev")
        XCTAssertEqual(inferred.kind, .devScript)
    }

    func testNonExecutableBinDevWithMalformedShebangFallsBackToSh() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/dev-bad")
        fs.add(at: root.appendingPathComponent("bin/dev"), text: "#!\necho dev\n")

        let inferred = CommandInferer(fileSystem: fs, toolPresence: MockToolPresence()).infer(at: root)

        XCTAssertEqual(inferred.command, "/bin/sh bin/dev")
        XCTAssertEqual(inferred.kind, .devScript)
    }

    func testProcessComposeHasPriorityOverProcfileAndPackage() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/pc")
        fs.add(at: root.appendingPathComponent("process-compose.yaml"), text: "version: \"0.5\"\n")
        fs.add(at: root.appendingPathComponent("Procfile.dev"), text: "web: pnpm dev\n")
        fs.add(at: root.appendingPathComponent("package.json"), json: [
            "scripts": ["dev": "next dev"],
            "dependencies": ["next": "14.0.0"]
        ])

        let inferred = CommandInferer(
            fileSystem: fs,
            toolPresence: MockToolPresence(installed: ["process-compose", "overmind"])
        ).infer(at: root)

        XCTAssertEqual(inferred.command, "process-compose -f process-compose.yaml up")
        XCTAssertEqual(inferred.kind, .processCompose)
    }

    func testProcessComposeYmlUsesExplicitFile() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/pc-yml")
        fs.add(at: root.appendingPathComponent("process-compose.yml"), text: "version: \"0.5\"\n")

        let inferred = CommandInferer(
            fileSystem: fs,
            toolPresence: MockToolPresence(installed: ["process-compose"])
        ).infer(at: root)

        XCTAssertEqual(inferred.command, "process-compose -f process-compose.yml up")
        XCTAssertEqual(inferred.kind, .processCompose)
    }

    func testMissingProcessComposeDoesNotFallBackToOtherFrameworks() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/pc-missing")
        fs.add(at: root.appendingPathComponent("process-compose.yaml"), text: "version: \"0.5\"\n")
        fs.add(at: root.appendingPathComponent("package.json"), json: [
            "scripts": ["dev": "next dev"],
            "dependencies": ["next": "14.0.0"]
        ])

        let inferred = CommandInferer(fileSystem: fs, toolPresence: MockToolPresence()).infer(at: root)

        XCTAssertEqual(inferred.command, "")
        XCTAssertEqual(inferred.kind, .processCompose)
        XCTAssertTrue(inferred.notes.contains(where: { $0.contains("brew install process-compose") }))
    }

    func testProcfileDevHasPriorityOverProcfileAndPackage() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/procfile")
        fs.add(at: root.appendingPathComponent("Procfile"), text: "web: npm start\n")
        fs.add(at: root.appendingPathComponent("Procfile.dev"), text: "web: pnpm dev\n")
        fs.add(at: root.appendingPathComponent("package.json"), json: [
            "scripts": ["dev": "next dev"],
            "dependencies": ["next": "14.0.0"]
        ])

        let inferred = CommandInferer(
            fileSystem: fs,
            toolPresence: MockToolPresence(installed: ["overmind"])
        ).infer(at: root)

        XCTAssertEqual(inferred.command, "overmind start -f Procfile.dev -N")
        XCTAssertEqual(inferred.kind, .procfile)
    }

    func testMissingOvermindDoesNotFallBackToPackage() {
        let fs = MockFS()
        let root = URL(fileURLWithPath: "/procfile-missing")
        fs.add(at: root.appendingPathComponent("Procfile"), text: "web: pnpm dev\n")
        fs.add(at: root.appendingPathComponent("package.json"), json: [
            "scripts": ["dev": "next dev"],
            "dependencies": ["next": "14.0.0"]
        ])

        let inferred = CommandInferer(fileSystem: fs, toolPresence: MockToolPresence()).infer(at: root)

        XCTAssertEqual(inferred.command, "")
        XCTAssertEqual(inferred.kind, .procfile)
        XCTAssertTrue(inferred.notes.contains(where: { $0.contains("brew install overmind") }))
    }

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

final class MockFS: FileSystemReader, @unchecked Sendable {
    private var files: [URL: Data] = [:]
    private var executableFiles: Set<URL> = []

    func add(at url: URL, text: String, executable: Bool = false) {
        files[url] = text.data(using: .utf8) ?? Data()
        if executable { executableFiles.insert(url) }
    }

    func add(at url: URL, json: Any) {
        files[url] = try? JSONSerialization.data(withJSONObject: json)
    }

    func fileExists(at url: URL) -> Bool {
        files[url] != nil
    }

    func isExecutableFile(at url: URL) -> Bool {
        executableFiles.contains(url)
    }

    func read(at url: URL) -> Data? {
        files[url]
    }
}

struct MockToolPresence: ToolPresenceChecking {
    var installed: Set<String> = []

    func isInstalled(_ binary: String) -> Bool {
        installed.contains(binary)
    }
}
