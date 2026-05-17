import Foundation

enum AIAgent: String, CaseIterable, Codable {
    case claude
    case codex

    var binary: String {
        switch self {
        case .claude: return "claude"
        case .codex:  return "codex"
        }
    }

    var displayName: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex:  return "Codex"
        }
    }

    var installCommand: String {
        switch self {
        case .claude: return "npm install -g @anthropic-ai/claude-code"
        case .codex:  return "npm install -g @openai/codex"
        }
    }

    var docsURL: URL {
        switch self {
        case .claude: return URL(string: "https://docs.claude.com/en/docs/claude-code/setup")!
        case .codex:  return URL(string: "https://github.com/openai/codex")!
        }
    }
}
