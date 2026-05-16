import Foundation

struct PortSniffer {
    private static let pattern = #/https?://(?:localhost|127\.0\.0\.1|0\.0\.0\.0)(?::(\d+))/#

    func firstPort(in text: String) -> Int? {
        for match in text.matches(of: Self.pattern) {
            if let port = Int(match.output.1) {
                return port
            }
        }
        return matchLooseListening(text: text)
    }

    private func matchLooseListening(text: String) -> Int? {
        let pattern = #/listening (?:on )?(?:port )?(\d{2,5})/#.ignoresCase()
        for match in text.matches(of: pattern) {
            if let port = Int(match.output.1) { return port }
        }
        return nil
    }
}
