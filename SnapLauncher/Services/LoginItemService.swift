import Foundation
import AppKit
import ServiceManagement

enum LoginItemService {
    static var status: SMAppService.Status {
        SMAppService.mainApp.status
    }

    static var isEnabled: Bool {
        status == .enabled
    }

    static var needsApproval: Bool {
        status == .requiresApproval
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            if status != .enabled {
                try SMAppService.mainApp.register()
            }
        } else {
            if status == .enabled || status == .requiresApproval {
                try SMAppService.mainApp.unregister()
            }
        }
    }

    static var statusDescription: String {
        switch status {
        case .notRegistered: return "未注册"
        case .enabled: return "已启用"
        case .requiresApproval: return "需在系统设置中确认"
        case .notFound: return "未找到"
        @unknown default: return "未知"
        }
    }

    static func openLoginItemsPreferences() {
        let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!
        NSWorkspace.shared.open(url)
    }
}
