import Foundation

struct LogLine: Identifiable, Hashable, Sendable {
    enum Stream: String, Sendable { case stdout, stderr, meta }

    let id: UInt64
    let timestamp: Date
    let stream: Stream
    let text: String
}
