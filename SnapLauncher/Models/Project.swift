import Foundation

struct Project: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var path: URL
    var customCommand: String?
    var envFile: String?
    var manualPort: Int?
    var autoOpenBrowser: Bool
    var sortOrder: Int

    init(
        id: UUID = UUID(),
        name: String,
        path: URL,
        customCommand: String? = nil,
        envFile: String? = ".env",
        manualPort: Int? = nil,
        autoOpenBrowser: Bool = true,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.name = name
        self.path = path
        self.customCommand = customCommand
        self.envFile = envFile
        self.manualPort = manualPort
        self.autoOpenBrowser = autoOpenBrowser
        self.sortOrder = sortOrder
    }
}

extension Project {
    static func displayName(for path: URL) -> String {
        path.lastPathComponent.isEmpty ? path.path : path.lastPathComponent
    }
}
