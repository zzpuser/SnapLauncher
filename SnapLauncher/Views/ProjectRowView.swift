import SwiftUI

struct ProjectRowView: View {
    @Environment(ProjectStore.self) private var store
    @Environment(RuntimeStore.self) private var runtime
    @Environment(\.openWindow) private var openWindow
    let project: Project

    private var status: ProjectStatus { runtime.status(of: project.id) }

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(status.color)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                Text(project.name)
                    .font(.body)
                    .lineLimit(1)
                Text(status.label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)

            controls
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            openWindow(id: "edit-project", value: project.id)
        }
        .contextMenu {
            Button("编辑…") {
                openWindow(id: "edit-project", value: project.id)
            }
            Button("查看日志") {
                openWindow(id: "log", value: project.id)
            }
            if status.isActive {
                Button("重启") {
                    Task { await LaunchService.restartProject(project) }
                }
                .disabled(status == .stopping)
            }
            Button("在访达中显示") {
                NSWorkspace.shared.activateFileViewerSelecting([project.path])
            }
            Divider()
            Button("用 Claude Code 打开") {
                AIAgentLauncher.launch(agent: .claude, project: project)
            }
            Button("用 Codex 打开") {
                AIAgentLauncher.launch(agent: .codex, project: project)
            }
            Divider()
            Button("移除", role: .destructive) {
                Task { @MainActor in
                    await LaunchService.stopProject(project)
                    runtime.forgetLastKnownPort(for: project.id)
                    store.remove(project.id)
                }
            }
        }
    }

    @ViewBuilder
    private var controls: some View {
        HStack(spacing: 4) {
            if let port = status.port, let url = URL(string: "http://localhost:\(port)") {
                button(systemName: "safari", tooltip: "打开 http://localhost:\(port)") {
                    NSWorkspace.shared.open(url)
                }
            }
            if status.isActive {
                button(systemName: "stop.fill", tooltip: "停止") {
                    Task { await LaunchService.stopProject(project) }
                }
                .disabled(status == .stopping)
            } else {
                button(systemName: "play.fill", tooltip: "启动") {
                    LaunchService.startProject(project)
                }
            }
        }
    }

    private func button(systemName: String, tooltip: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .frame(width: 22, height: 22)
        }
        .buttonStyle(.borderless)
        .help(tooltip)
    }
}
