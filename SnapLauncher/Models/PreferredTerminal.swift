import Foundation
import AppKit

enum PreferredTerminal: String, CaseIterable, Codable {
    case terminal = "com.apple.Terminal"
    case ghostty  = "com.mitchellh.ghostty"
    case iterm2   = "com.googlecode.iterm2"

    var displayName: String {
        switch self {
        case .terminal: return "Terminal"
        case .ghostty:  return "Ghostty"
        case .iterm2:   return "iTerm2"
        }
    }

    var bundleID: String { rawValue }

    var isInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
    }
}

enum PreferredTerminalStore {
    private static let key = "preferredTerminal"

    static var current: PreferredTerminal {
        get {
            if let raw = UserDefaults.standard.string(forKey: key),
               let value = PreferredTerminal(rawValue: raw) {
                return value
            }
            return .terminal
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: key)
        }
    }
}
