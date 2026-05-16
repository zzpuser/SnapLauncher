import Foundation
import SwiftUI

enum ProjectStatus: Equatable, Sendable {
    case stopped
    case starting
    case running(port: Int?)
    case failed(reason: String)

    var isActive: Bool {
        switch self {
        case .stopped, .failed: return false
        case .starting, .running: return true
        }
    }

    var port: Int? {
        if case .running(let port) = self { return port }
        return nil
    }

    var label: String {
        switch self {
        case .stopped: return "已停止"
        case .starting: return "启动中…"
        case .running(let port?): return "运行中 :\(port)"
        case .running(nil): return "运行中"
        case .failed(let reason): return "失败：\(reason)"
        }
    }

    var color: Color {
        switch self {
        case .stopped: return .secondary
        case .starting: return .yellow
        case .running: return .green
        case .failed: return .red
        }
    }
}
