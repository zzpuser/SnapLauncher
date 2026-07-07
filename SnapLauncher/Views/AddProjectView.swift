import SwiftUI
import AppKit

struct AddProjectView: View {
    @Environment(ProjectStore.self) private var store
    let initialPath: URL?
    let editingProject: Project?
    let onClose: () -> Void

    @State private var name: String = ""
    @State private var path: URL?
    @State private var inferred: InferredCommand?
    @State private var command: String = ""
    @State private var autoOpen: Bool = true
    @State private var manualPort: String = ""
    @State private var envFile: String = ".env"
    @State private var didHydrate: Bool = false

    private var isEditing: Bool { editingProject != nil }
    private var canSave: Bool {
        path != nil && !name.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("名称").gridLabel()
                    TextField("项目名称", text: $name)
                        .textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("启动命令").gridLabel()
                    TextField("pnpm run dev", text: $command)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                }
                GridRow {
                    Text("环境文件").gridLabel()
                    TextField(".env", text: $envFile)
                        .textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("兜底端口").gridLabel()
                    TextField("3000", text: $manualPort)
                        .textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Color.clear.frame(width: 1, height: 1)
                    Toggle("识别到端口后自动打开浏览器", isOn: $autoOpen)
                        .toggleStyle(.checkbox)
                }
            }

            if let notes = inferred?.notes, !notes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(notes, id: \.self) { note in
                        Label(note, systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer(minLength: 0)

            footer
        }
        .padding(20)
        .frame(minWidth: 460)
        .onAppear { hydrate() }
        .onExitCommand { onClose() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if let kind = inferred?.kind, kind != .unknown {
                    badge(kind.rawValue)
                }
                Text(displayPath)
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(path?.path ?? "")
                Spacer(minLength: 4)
                Button("选择…") { choose() }
                    .controlSize(.small)
            }
        }
    }

    private var displayPath: String {
        guard let path = path else { return "尚未选择目录" }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let raw = path.path
        if raw.hasPrefix(home) {
            return "~" + raw.dropFirst(home.count)
        }
        return raw
    }

    private var footer: some View {
        HStack {
            if isEditing {
                Button("删除", role: .destructive) { delete() }
                    .keyboardShortcut(.delete, modifiers: .command)
            }
            Spacer()
            Button(isEditing ? "更新" : "保存") { save() }
                .buttonStyle(.borderedProminent)
                .disabled(!canSave)
                .keyboardShortcut(.return)
        }
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.accentColor.opacity(0.15))
            .foregroundStyle(.tint)
            .clipShape(Capsule())
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            applyPath(url)
        }
    }

    private func applyPath(_ url: URL) {
        path = url
        if name.isEmpty { name = Project.displayName(for: url) }
        inferCommand(at: url)
    }

    private func hydrate() {
        guard !didHydrate else { return }
        didHydrate = true
        if let project = editingProject {
            name = project.name
            path = project.path
            command = project.customCommand ?? ""
            envFile = project.envFile ?? ""
            manualPort = project.manualPort.map(String.init) ?? ""
            autoOpen = project.autoOpenBrowser
            inferCommand(at: project.path)
        } else if let initialPath {
            applyPath(initialPath)
        }
    }

    /// 命令识别涉及 CLI 探测（可能同步 spawn shell 加载 .zshrc），放到后台执行避免卡 UI。
    private func inferCommand(at url: URL) {
        Task.detached(priority: .userInitiated) {
            let result = CommandInferer().infer(at: url)
            await MainActor.run {
                // 用户可能已切换到其他目录，过期结果直接丢弃。
                guard path == url else { return }
                inferred = result
                if command.isEmpty { command = result.command }
            }
        }
    }

    private func save() {
        guard let path else { return }
        let trimmed = command.trimmingCharacters(in: .whitespaces)
        let portInt = Int(manualPort.trimmingCharacters(in: .whitespaces))
        let envName = envFile.trimmingCharacters(in: .whitespaces)
        let isDefaultInferred = inferred?.command == trimmed

        if var project = editingProject {
            let pathChanged = project.path != path
            project.name = name
            project.path = path
            project.customCommand = (trimmed.isEmpty || isDefaultInferred) ? nil : trimmed
            project.envFile = envName.isEmpty ? nil : envName
            project.manualPort = portInt
            project.autoOpenBrowser = autoOpen

            if pathChanged, RuntimeStore.shared.status(of: project.id).isActive {
                let snapshot = project
                Task { @MainActor in
                    await LaunchService.stopProject(snapshot)
                    store.update(snapshot)
                }
            } else {
                store.update(project)
            }
        } else {
            let project = Project(
                name: name,
                path: path,
                customCommand: (trimmed.isEmpty || isDefaultInferred) ? nil : trimmed,
                envFile: envName.isEmpty ? nil : envName,
                manualPort: portInt,
                autoOpenBrowser: autoOpen
            )
            store.add(project)
        }
        onClose()
    }

    private func delete() {
        guard let project = editingProject else { return }
        let alert = NSAlert()
        alert.messageText = "确定要移除 \(project.name) 吗？"
        alert.informativeText = "项目将从 SnapLauncher 列表中移除，磁盘上的文件夹不会被删除。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "移除")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task { @MainActor in
            await LaunchService.stopProject(project)
            RuntimeStore.shared.forgetLastKnownPort(for: project.id)
            store.remove(project.id)
            onClose()
        }
    }
}

private extension Text {
    func gridLabel() -> some View {
        self
            .foregroundStyle(.secondary)
            .frame(width: 76, alignment: .trailing)
            .gridCellAnchor(.trailing)
    }
}
