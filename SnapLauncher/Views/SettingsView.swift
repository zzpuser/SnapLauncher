import SwiftUI
import AppKit

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("通用", systemImage: "gearshape") }
            ProjectsSettingsView()
                .tabItem { Label("项目", systemImage: "folder") }
            AboutSettingsView()
                .tabItem { Label("关于", systemImage: "info.circle") }
        }
        .frame(width: 540, height: 420)
    }
}

private struct GeneralSettingsView: View {
    @State private var loginItemEnabled: Bool = LoginItemService.isEnabled
    @State private var loginItemStatus: String = LoginItemService.statusDescription
    @State private var loginItemNeedsApproval: Bool = LoginItemService.needsApproval
    @State private var loginItemError: String?
    @State private var isApplying: Bool = false
    @State private var preferredTerminal: PreferredTerminal = PreferredTerminalStore.current

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $loginItemEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("开机自动启动")
                        Text("登录 Mac 后自动驻留在菜单栏")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(isApplying)
                .onChange(of: loginItemEnabled) { _, new in
                    applyLoginItemChange(to: new)
                }
                LabeledContent("当前状态") {
                    Text(loginItemStatus)
                        .foregroundStyle(.secondary)
                }
                if loginItemNeedsApproval {
                    HStack(spacing: 6) {
                        Label("macOS 需要你在系统设置中确认", systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("打开登录项设置") {
                            LoginItemService.openLoginItemsPreferences()
                        }
                        .controlSize(.small)
                    }
                }
                if let loginItemError {
                    Label(loginItemError, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                        .font(.caption)
                }
            } header: {
                Text("启动").font(.headline)
            }

            Section {
                Picker(selection: $preferredTerminal) {
                    ForEach(PreferredTerminal.allCases, id: \.self) { t in
                        Text(t.isInstalled ? t.displayName : "\(t.displayName)（未安装）")
                            .tag(t)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("默认终端 App")
                        Text("「用 Claude Code / Codex 打开」时调起这里选中的终端")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .onChange(of: preferredTerminal) { _, new in
                    PreferredTerminalStore.current = new
                }
            } header: {
                Text("AI Agent").font(.headline)
            }

            Section {
                infoRow(systemImage: "terminal", title: "子进程执行环境",
                        detail: "通过 /bin/zsh -ilc 启动，继承你 .zshrc / .zprofile 中的 PATH")
                infoRow(systemImage: "network", title: "端口识别",
                        detail: "从 stdout/stderr 抓取 http://localhost:xxxx，识别后自动打开浏览器")
                infoRow(systemImage: "stop.circle", title: "停止策略",
                        detail: "SIGTERM 优雅退出，8 秒未退则 SIGKILL")
            } header: {
                Text("运行行为").font(.headline)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(onAppearAndForegroundRefresh)
    }

    private func infoRow(systemImage: String, title: String, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: systemImage)
                .foregroundStyle(.tint)
                .frame(width: 18, alignment: .center)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    private func applyLoginItemChange(to desired: Bool) {
        guard !isApplying else { return }
        isApplying = true
        do {
            try LoginItemService.setEnabled(desired)
            loginItemError = nil
        } catch {
            loginItemError = error.localizedDescription
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 200_000_000)
            refreshLoginItemState()
            isApplying = false
        }
    }

    private func refreshLoginItemState() {
        loginItemStatus = LoginItemService.statusDescription
        loginItemNeedsApproval = LoginItemService.needsApproval
        let actual = LoginItemService.isEnabled
        if loginItemEnabled != actual {
            loginItemEnabled = actual
        }
    }
}

private extension GeneralSettingsView {
    var onAppearAndForegroundRefresh: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear { refreshLoginItemState() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                refreshLoginItemState()
            }
    }
}

private struct ProjectsSettingsView: View {
    @Environment(ProjectStore.self) private var store
    @Environment(RuntimeStore.self) private var runtime
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            if store.projects.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(store.projects) { project in
                        ProjectSettingsRow(project: project) {
                            openWindow(id: "edit-project", value: project.id)
                        } openLog: {
                            openWindow(id: "log", value: project.id)
                        } reveal: {
                            NSWorkspace.shared.activateFileViewerSelecting([project.path])
                        } remove: {
                            confirmRemove(project)
                        }
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }

            Divider()

            HStack(spacing: 10) {
                Text("共 \(store.projects.count) 个项目")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    openWindow(id: "add-project", value: URL?.none)
                } label: {
                    Label("添加项目", systemImage: "plus")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "folder.badge.questionmark")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text("还没有项目")
                .foregroundStyle(.secondary)
            Text("点击下方「添加项目」或拖入项目文件夹到菜单栏 popover")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }

    private func confirmRemove(_ project: Project) {
        let alert = NSAlert()
        alert.messageText = "确定要移除 \(project.name) 吗？"
        alert.informativeText = "项目将从 SnapLauncher 列表中移除，磁盘上的文件夹不会被删除。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "移除")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task { @MainActor in
            await LaunchService.stopProject(project)
            runtime.forgetLastKnownPort(for: project.id)
            store.remove(project.id)
        }
    }
}

private struct ProjectSettingsRow: View {
    @Environment(RuntimeStore.self) private var runtime
    let project: Project
    let edit: () -> Void
    let openLog: () -> Void
    let reveal: () -> Void
    let remove: () -> Void

    private var status: ProjectStatus { runtime.status(of: project.id) }

    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(status.color).frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                Text(project.name)
                    .font(.body)
                    .lineLimit(1)
                Text(displayPath)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(project.path.path)
            }

            Spacer(minLength: 4)

            Text(status.label)
                .font(.caption)
                .foregroundStyle(.secondary)

            Menu {
                Button("编辑…", action: edit)
                Button("查看日志", action: openLog)
                Button("在访达中显示", action: reveal)
                Divider()
                Button("移除", role: .destructive, action: remove)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: edit)
    }

    private var displayPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let raw = project.path.path
        if raw.hasPrefix(home) { return "~" + raw.dropFirst(home.count) }
        return raw
    }
}

private struct AboutSettingsView: View {
    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
    }
    private var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }
    private var bundleID: String {
        Bundle.main.bundleIdentifier ?? "com.zzp.SnapLauncher"
    }

    var body: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 0)

            Image(systemName: "bolt.fill")
                .font(.system(size: 56))
                .foregroundStyle(.tint)
                .padding(.bottom, 4)

            Text("SnapLauncher")
                .font(.title.bold())

            Text("vibecoding web 项目的菜单栏快速启动器")
                .font(.callout)
                .foregroundStyle(.secondary)

            VStack(spacing: 4) {
                HStack(spacing: 6) {
                    Text("版本 \(version) (\(build))")
                        .foregroundStyle(.secondary)
                    Button {
                        copy("\(version) (\(build))")
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .imageScale(.small)
                    }
                    .buttonStyle(.borderless)
                    .help("复制版本号")
                }
                HStack(spacing: 6) {
                    Text(bundleID)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.tertiary)
                    Button {
                        copy(bundleID)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .imageScale(.small)
                    }
                    .buttonStyle(.borderless)
                    .help("复制 Bundle ID")
                }
            }

            Spacer(minLength: 0)

            Text("© 2026 zzp")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
