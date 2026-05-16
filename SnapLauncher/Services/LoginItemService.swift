import Foundation
import ServiceManagement

enum LoginItemService {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
        } else {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
        }
    }

    static var statusDescription: String {
        switch SMAppService.mainApp.status {
        case .notRegistered: return "未注册"
        case .enabled: return "已启用"
        case .requiresApproval: return "需在系统设置中确认"
        case .notFound: return "未找到"
        @unknown default: return "未知"
        }
    }
}
