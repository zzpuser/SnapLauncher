import Foundation

enum ProjectKind: String, Sendable {
    case devScript = "Dev Script"
    case processCompose = "Process Compose"
    case procfile = "Procfile"
    case node = "Node.js"
    case nextjs = "Next.js"
    case vite = "Vite"
    case astro = "Astro"
    case nuxt = "Nuxt"
    case bun = "Bun"
    case deno = "Deno"
    case go = "Go"
    case dockerCompose = "Docker Compose"
    case streamlit = "Streamlit"
    case fastapi = "FastAPI"
    case flask = "Flask"
    case django = "Django"
    case python = "Python"
    case unknown = "Unknown"
}

struct InferredCommand: Equatable, Sendable {
    var command: String
    var kind: ProjectKind
    var notes: [String]
}

struct CommandInferer {
    let fileSystem: any FileSystemReader
    let toolPresence: any ToolPresenceChecking

    init(
        fileSystem: any FileSystemReader = FileManagerReader(),
        toolPresence: any ToolPresenceChecking = ShellToolPresence.shared
    ) {
        self.fileSystem = fileSystem
        self.toolPresence = toolPresence
    }

    func infer(at projectURL: URL) -> InferredCommand {
        if let devScript = inferDevScript(at: projectURL) {
            return devScript
        }
        if let processCompose = inferProcessCompose(at: projectURL) {
            return processCompose
        }
        if let procfile = inferProcfile(at: projectURL) {
            return procfile
        }

        let pkgJSON = projectURL.appendingPathComponent("package.json")
        let hasPackage = fileSystem.fileExists(at: pkgJSON)
        let hasBunSignals = fileSystem.fileExists(at: projectURL.appendingPathComponent("bun.lock"))
            || fileSystem.fileExists(at: projectURL.appendingPathComponent("bun.lockb"))
            || fileSystem.fileExists(at: projectURL.appendingPathComponent("bunfig.toml"))

        if hasPackage, hasBunSignals, let data = fileSystem.read(at: pkgJSON) {
            return inferBun(packageData: data)
        }
        if hasPackage, let data = fileSystem.read(at: pkgJSON) {
            return inferNode(packageData: data, projectURL: projectURL)
        }

        for denoManifest in ["deno.json", "deno.jsonc"] {
            let url = projectURL.appendingPathComponent(denoManifest)
            if fileSystem.fileExists(at: url), let data = fileSystem.read(at: url) {
                return inferDeno(manifestData: data)
            }
        }

        let goMod = projectURL.appendingPathComponent("go.mod")
        if fileSystem.fileExists(at: goMod) {
            return inferGo(projectURL: projectURL)
        }

        for composeName in ["docker-compose.yml", "docker-compose.yaml", "compose.yml", "compose.yaml"] {
            if fileSystem.fileExists(at: projectURL.appendingPathComponent(composeName)) {
                return inferDockerCompose(file: composeName)
            }
        }

        let pyproject = projectURL.appendingPathComponent("pyproject.toml")
        if fileSystem.fileExists(at: pyproject), let data = fileSystem.read(at: pyproject) {
            return inferPython(tomlData: data, projectURL: projectURL, usesUV: true)
        }

        let requirements = projectURL.appendingPathComponent("requirements.txt")
        if fileSystem.fileExists(at: requirements), let data = fileSystem.read(at: requirements) {
            return inferPython(tomlData: data, projectURL: projectURL, usesUV: false)
        }

        return InferredCommand(
            command: "",
            kind: .unknown,
            notes: ["未检测到 bin/dev / process-compose.yaml / Procfile / package.json / pyproject.toml / requirements.txt / deno.json / go.mod / docker-compose — 请手动设置启动命令。"]
        )
    }

    private func inferDevScript(at projectURL: URL) -> InferredCommand? {
        let scriptURL = projectURL.appendingPathComponent("bin/dev")
        guard fileSystem.fileExists(at: scriptURL) else { return nil }
        if fileSystem.isExecutableFile(at: scriptURL) {
            return InferredCommand(command: "bin/dev", kind: .devScript, notes: [])
        }
        let interpreter = shebangInterpreter(at: scriptURL)
        return InferredCommand(
            command: "\(interpreter) bin/dev",
            kind: .devScript,
            notes: [
                "检测到 bin/dev，但文件不可执行；将通过 \(interpreter) bin/dev 启动。",
                "建议执行 `chmod +x bin/dev` 使其可直接运行。"
            ]
        )
    }

    /// 读取 bin/dev 首行 shebang，解析出解释器命令；无 shebang 或解析失败则退回 /bin/sh。
    private func shebangInterpreter(at scriptURL: URL) -> String {
        guard let data = fileSystem.read(at: scriptURL),
              let text = String(data: data, encoding: .utf8) else {
            return "/bin/sh"
        }
        guard let firstLine = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first,
              firstLine.hasPrefix("#!") else {
            return "/bin/sh"
        }
        let shebang = firstLine.dropFirst(2).trimmingCharacters(in: .whitespaces)
        let parts = shebang.split(separator: " ").map(String.init)
        guard let first = parts.first, !first.isEmpty else { return "/bin/sh" }

        if first.hasSuffix("/env"), parts.count > 1 {
            return parts[1]
        }
        return first
    }

    private func inferProcessCompose(at projectURL: URL) -> InferredCommand? {
        let candidates = ["process-compose.yaml", "process-compose.yml"]
        guard let file = candidates.first(where: {
            fileSystem.fileExists(at: projectURL.appendingPathComponent($0))
        }) else {
            return nil
        }
        guard toolPresence.isInstalled("process-compose") else {
            return InferredCommand(
                command: "",
                kind: .processCompose,
                notes: ["检测到 \(file)，但未找到 process-compose。请先执行 `brew install process-compose`，或手动设置启动命令。"]
            )
        }
        let command = "process-compose -f \(file) up"
        return InferredCommand(
            command: command,
            kind: .processCompose,
            notes: ["检测到 \(file)，由 Process Compose 编排多服务。"]
        )
    }

    private func inferProcfile(at projectURL: URL) -> InferredCommand? {
        let candidates = ["Procfile.dev", "Procfile"]
        guard let file = candidates.first(where: {
            fileSystem.fileExists(at: projectURL.appendingPathComponent($0))
        }) else {
            return nil
        }
        guard toolPresence.isInstalled("overmind") else {
            return InferredCommand(
                command: "",
                kind: .procfile,
                notes: ["检测到 \(file)，但未找到 overmind。请先执行 `brew install overmind`，或手动设置启动命令。"]
            )
        }
        return InferredCommand(
            command: "overmind start -f \(file) -N",
            kind: .procfile,
            notes: ["检测到 \(file)，由 Overmind 编排多进程。"]
        )
    }

    private func inferBun(packageData: Data) -> InferredCommand {
        let pkg = (try? JSONSerialization.jsonObject(with: packageData)) as? [String: Any] ?? [:]
        let scripts = pkg["scripts"] as? [String: String] ?? [:]
        let scriptName: String?
        if scripts["dev"] != nil { scriptName = "dev" }
        else if scripts["start"] != nil { scriptName = "start" }
        else if scripts["serve"] != nil { scriptName = "serve" }
        else { scriptName = nil }

        guard let name = scriptName else {
            return InferredCommand(
                command: "",
                kind: .bun,
                notes: ["package.json 没有 dev/start/serve 脚本 — 请手动设置启动命令。"]
            )
        }
        return InferredCommand(command: "bun run \(name)", kind: .bun, notes: [])
    }

    private func inferDeno(manifestData: Data) -> InferredCommand {
        var notes: [String] = []
        let raw = String(data: manifestData, encoding: .utf8) ?? ""
        let stripped = stripJSONCComments(raw)
        guard let json = try? JSONSerialization.jsonObject(
                with: Data(stripped.utf8),
                options: [.fragmentsAllowed]) as? [String: Any]
        else {
            notes.append("deno.json 解析失败 — 请手动设置启动命令。")
            return InferredCommand(command: "", kind: .deno, notes: notes)
        }
        let tasks = json["tasks"] as? [String: Any] ?? [:]
        let taskName: String?
        if tasks["dev"] != nil { taskName = "dev" }
        else if tasks["start"] != nil { taskName = "start" }
        else if tasks["serve"] != nil { taskName = "serve" }
        else { taskName = nil }

        guard let name = taskName else {
            notes.append("deno.json 中没有 dev/start/serve task — 请手动设置启动命令。")
            return InferredCommand(command: "", kind: .deno, notes: notes)
        }
        return InferredCommand(command: "deno task \(name)", kind: .deno, notes: notes)
    }

    private func inferGo(projectURL: URL) -> InferredCommand {
        let hasAir = fileSystem.fileExists(at: projectURL.appendingPathComponent(".air.toml"))
        if hasAir {
            return InferredCommand(
                command: "air",
                kind: .go,
                notes: ["检测到 .air.toml；若 air 未安装，请改用 `go run .` 或运行 `go install github.com/air-verse/air@latest`。"]
            )
        }
        if fileSystem.fileExists(at: projectURL.appendingPathComponent("main.go")) {
            return InferredCommand(command: "go run .", kind: .go, notes: [])
        }
        return InferredCommand(
            command: "",
            kind: .go,
            notes: ["未找到 main.go 或 .air.toml — 请手动指定启动命令。"]
        )
    }

    private func inferDockerCompose(file: String) -> InferredCommand {
        InferredCommand(
            command: "docker compose -f \(file) up",
            kind: .dockerCompose,
            notes: ["停止时会优雅向 docker compose 进程组发 SIGTERM，容器随之关闭。"]
        )
    }

    private func stripJSONCComments(_ raw: String) -> String {
        var output: [Character] = []
        var i = raw.startIndex
        var inString = false
        while i < raw.endIndex {
            let c = raw[i]
            if c == "\"" {
                inString.toggle()
                output.append(c)
                i = raw.index(after: i)
                continue
            }
            if !inString, c == "/", raw.index(after: i) < raw.endIndex {
                let next = raw[raw.index(after: i)]
                if next == "/" {
                    while i < raw.endIndex, raw[i] != "\n" { i = raw.index(after: i) }
                    continue
                }
                if next == "*" {
                    i = raw.index(i, offsetBy: 2)
                    while i < raw.endIndex {
                        if raw[i] == "*", raw.index(after: i) < raw.endIndex, raw[raw.index(after: i)] == "/" {
                            i = raw.index(i, offsetBy: 2)
                            break
                        }
                        i = raw.index(after: i)
                    }
                    continue
                }
            }
            output.append(c)
            i = raw.index(after: i)
        }
        return String(output)
    }

    private func inferNode(packageData: Data, projectURL: URL) -> InferredCommand {
        let pkg = (try? JSONSerialization.jsonObject(with: packageData)) as? [String: Any] ?? [:]
        let scripts = pkg["scripts"] as? [String: String] ?? [:]
        let deps = (pkg["dependencies"] as? [String: Any] ?? [:]).keys
        let devDeps = (pkg["devDependencies"] as? [String: Any] ?? [:]).keys
        let allDeps = Set(deps).union(devDeps)

        let kind: ProjectKind
        if allDeps.contains("next") { kind = .nextjs }
        else if allDeps.contains("vite") { kind = .vite }
        else if allDeps.contains("astro") { kind = .astro }
        else if allDeps.contains("nuxt") { kind = .nuxt }
        else { kind = .node }

        let hasPnpmLock = fileSystem.fileExists(at: projectURL.appendingPathComponent("pnpm-lock.yaml"))
        let hasYarnLock = fileSystem.fileExists(at: projectURL.appendingPathComponent("yarn.lock"))
        let runner: String
        if hasPnpmLock { runner = "pnpm" }
        else if hasYarnLock { runner = "yarn" }
        else { runner = "pnpm" }

        let scriptName: String
        if scripts["dev"] != nil { scriptName = "dev" }
        else if scripts["start"] != nil { scriptName = "start" }
        else if scripts["serve"] != nil { scriptName = "serve" }
        else {
            return InferredCommand(
                command: "",
                kind: kind,
                notes: ["package.json 没有 dev/start/serve 脚本 — 请手动设置启动命令。"]
            )
        }

        var notes: [String] = []
        if runner == "pnpm" && !hasPnpmLock {
            notes.append("默认使用 pnpm（未检测到 lockfile）。若 pnpm 不在 PATH，会回退到 npm。")
        }

        return InferredCommand(
            command: "\(runner) run \(scriptName)",
            kind: kind,
            notes: notes
        )
    }

    private func inferPython(tomlData: Data, projectURL: URL, usesUV: Bool) -> InferredCommand {
        let text = String(data: tomlData, encoding: .utf8) ?? ""
        let lower = text.lowercased()
        let prefix = usesUV ? "uv run " : ""
        var notes: [String] = []
        if !usesUV {
            notes.append("仅检测到 requirements.txt，建议执行 `uv init` 以获得更快的启动。")
        }

        if lower.contains("streamlit") {
            let entry = firstExisting(in: projectURL, candidates: ["streamlit_app.py", "app.py", "main.py"])
                ?? "app.py"
            return InferredCommand(
                command: "\(prefix)streamlit run \(entry)",
                kind: .streamlit,
                notes: notes
            )
        }
        if lower.contains("uvicorn") || lower.contains("fastapi") {
            let entry = firstExisting(in: projectURL, candidates: ["main.py", "app.py", "server.py"]) ?? "main"
            let module = entry.replacingOccurrences(of: ".py", with: "")
            return InferredCommand(
                command: "\(prefix)uvicorn \(module):app --reload",
                kind: .fastapi,
                notes: notes
            )
        }
        if lower.contains("flask") {
            let entry = firstExisting(in: projectURL, candidates: ["app.py", "main.py", "wsgi.py"]) ?? "app.py"
            let module = entry.replacingOccurrences(of: ".py", with: "")
            return InferredCommand(
                command: "\(prefix)flask --app \(module) run --debug",
                kind: .flask,
                notes: notes
            )
        }
        if lower.contains("django") {
            return InferredCommand(
                command: "\(prefix)python manage.py runserver",
                kind: .django,
                notes: notes
            )
        }

        notes.append("识别到 Python 项目，但未匹配到已知的 Web 框架依赖。")
        return InferredCommand(
            command: "",
            kind: .python,
            notes: notes
        )
    }

    private func firstExisting(in projectURL: URL, candidates: [String]) -> String? {
        for c in candidates {
            if fileSystem.fileExists(at: projectURL.appendingPathComponent(c)) {
                return c
            }
        }
        return nil
    }
}

protocol FileSystemReader: Sendable {
    func fileExists(at url: URL) -> Bool
    func isExecutableFile(at url: URL) -> Bool
    func read(at url: URL) -> Data?
}

struct FileManagerReader: FileSystemReader {
    func fileExists(at url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }
    func isExecutableFile(at url: URL) -> Bool {
        FileManager.default.isExecutableFile(atPath: url.path)
    }
    func read(at url: URL) -> Data? {
        try? Data(contentsOf: url)
    }
}

protocol ToolPresenceChecking: Sendable {
    func isInstalled(_ binary: String) -> Bool
}

/// 检查 CLI 是否在用户登录 shell PATH 中。结果按 binary 名缓存，App 生命周期内有效。
final class ShellToolPresence: ToolPresenceChecking, @unchecked Sendable {
    static let shared = ShellToolPresence()

    private let queue = DispatchQueue(label: "snaplauncher.shelltoolpresence")
    private var cache: [String: Bool] = [:]

    func isInstalled(_ binary: String) -> Bool {
        if let cached = queue.sync(execute: { cache[binary] }) {
            return cached
        }
        let installed = probe(binary)
        queue.sync { cache[binary] = installed }
        return installed
    }

    func invalidate() {
        queue.sync { cache.removeAll() }
    }

    private func probe(_ binary: String) -> Bool {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: ShellEnv.shellPath)
        task.arguments = ["-ilc", "command -v \(binary) >/dev/null 2>&1"]
        task.standardOutput = Pipe()
        task.standardError = Pipe()
        do {
            try task.run()
            task.waitUntilExit()
            return task.terminationStatus == 0
        } catch {
            return false
        }
    }
}
