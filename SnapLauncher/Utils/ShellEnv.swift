import Foundation

enum ShellEnv {
    static let shellPath = "/bin/zsh"

    static func arguments(for command: String) -> [String] {
        ["-ilc", "exec \(command)"]
    }

    static func dotenvDictionary(at url: URL) -> [String: String]? {
        guard let raw = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var dict: [String: String] = [:]
        for line in raw.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            guard let equalsIdx = trimmed.firstIndex(of: "=") else { continue }
            let key = String(trimmed[..<equalsIdx]).trimmingCharacters(in: .whitespaces)
            var value = String(trimmed[trimmed.index(after: equalsIdx)...]).trimmingCharacters(in: .whitespaces)
            if (value.hasPrefix("\"") && value.hasSuffix("\""))
                || (value.hasPrefix("'") && value.hasSuffix("'")) {
                value = String(value.dropFirst().dropLast())
            }
            if !key.isEmpty { dict[key] = value }
        }
        return dict.isEmpty ? nil : dict
    }
}
