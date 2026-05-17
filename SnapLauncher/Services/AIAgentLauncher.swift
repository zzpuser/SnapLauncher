import Foundation
import AppKit

@MainActor
enum AIAgentLauncher {
    static func launch(agent: AIAgent, project: Project) {
        guard CLIPresence.shared.isInstalled(agent) else {
            presentMissingCLIAlert(agent: agent)
            return
        }
        let terminal = PreferredTerminalStore.current
        do {
            try TerminalLauncher.open(directory: project.path, command: agent.binary, using: terminal)
        } catch {
            presentLaunchFailureAlert(agent: agent, terminal: terminal, error: error)
        }
    }

    private static func presentMissingCLIAlert(agent: AIAgent) {
        let alert = NSAlert()
        alert.messageText = "未检测到 \(agent.displayName)"
        alert.informativeText = """
        SnapLauncher 依靠你登录 shell（zsh -ilc）的 PATH 来定位 CLI。请按官方指引安装后重试：

        \(agent.installCommand)
        """
        alert.alertStyle = .warning
        alert.addButton(withTitle: "复制安装命令")
        alert.addButton(withTitle: "打开文档")
        alert.addButton(withTitle: "取消")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(agent.installCommand, forType: .string)
        case .alertSecondButtonReturn:
            NSWorkspace.shared.open(agent.docsURL)
        default:
            break
        }
    }

    private static func presentLaunchFailureAlert(agent: AIAgent, terminal: PreferredTerminal, error: Error) {
        let alert = NSAlert()
        alert.messageText = "启动 \(agent.displayName) 失败"
        alert.informativeText = "默认终端：\(terminal.displayName)\n\n\(error.localizedDescription)"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "好")
        alert.runModal()
    }
}
