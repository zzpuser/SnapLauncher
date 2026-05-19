import SwiftUI
import AppKit

@main
struct SnapLauncherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var projectStore = ProjectStore.shared
    @State private var runtimeStore = RuntimeStore.shared

    var body: some Scene {
        WindowGroup("添加项目", id: "add-project", for: URL.self) { $url in
            AddProjectHostView(initialPath: url)
                .environment(projectStore)
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)

        WindowGroup("编辑项目", id: "edit-project", for: Project.ID.self) { $projectID in
            EditProjectHostView(projectID: projectID)
                .environment(projectStore)
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)

        WindowGroup("日志", id: "log", for: Project.ID.self) { $projectID in
            if let id = projectID, let project = projectStore.project(with: id) {
                LogWindowView(project: project)
                    .environment(projectStore)
                    .environment(runtimeStore)
                    .frame(minWidth: 600, minHeight: 380)
            } else {
                Text("项目不存在")
                    .frame(minWidth: 400, minHeight: 200)
            }
        }

        Settings {
            SettingsView()
                .environment(projectStore)
                .environment(runtimeStore)
        }
    }
}

private struct AddProjectHostView: View {
    @Environment(\.dismissWindow) private var dismissWindow
    let initialPath: URL?

    var body: some View {
        AddProjectView(initialPath: initialPath, editingProject: nil) {
            dismissWindow(id: "add-project")
        }
    }
}

private struct EditProjectHostView: View {
    @Environment(ProjectStore.self) private var store
    @Environment(\.dismissWindow) private var dismissWindow
    let projectID: Project.ID?

    var body: some View {
        Group {
            if let id = projectID, let project = store.project(with: id) {
                AddProjectView(initialPath: nil, editingProject: project) {
                    dismissWindow(id: "edit-project")
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "questionmark.folder")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text("项目不存在")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var iconRefreshTimer: Timer?
    private var globalClickMonitor: Any?
    private var resignObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        configureStatusItem()

        let host = NSHostingController(rootView:
            MenuBarPanelView()
                .environment(ProjectStore.shared)
                .environment(RuntimeStore.shared)
                .frame(width: 380)
        )
        host.sizingOptions = [.intrinsicContentSize]

        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = host
        popover.delegate = self
        popover.contentSize = NSSize(width: 380, height: 240)

        iconRefreshTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshIcon() }
        }

        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.popover.isShown { self.popover.performClose(nil) }
            }
        }

        dismissAutoOpenedScenes()

        RuntimeRecovery.recoverOnLaunch()
    }

    private func dismissAutoOpenedScenes() {
        let suppressed: Set<String> = ["添加项目", "编辑项目", "日志", "Add Project", "Edit Project", "Log"]
        let popoverWindow = popover.contentViewController?.view.window
        let close: () -> Void = { [weak self] in
            guard let self else { return }
            let currentPopoverWindow = self.popover.contentViewController?.view.window
            for window in NSApp.windows where window.isVisible {
                if window === popoverWindow || window === currentPopoverWindow { continue }
                if window.className.contains("StatusBar") { continue }
                if suppressed.contains(window.title) || window.title.isEmpty {
                    window.close()
                }
            }
        }
        DispatchQueue.main.async(execute: close)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: close)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: close)
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        button.image = NSImage(systemSymbolName: "bolt", accessibilityDescription: "SnapLauncher")
        button.action = #selector(handleStatusButton(_:))
        button.target = self
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func refreshIcon() {
        let running = RuntimeStore.shared.hasAnyRunning
        let name = running ? "bolt.fill" : "bolt"
        statusItem?.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "SnapLauncher")
    }

    @objc private func handleStatusButton(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        installGlobalClickMonitor()
    }

    func closePopover() {
        popover.performClose(nil)
    }

    private func installGlobalClickMonitor() {
        if globalClickMonitor != nil { return }
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.popover.isShown else { return }
                self.popover.performClose(nil)
            }
        }
    }

    private func uninstallGlobalClickMonitor() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }

    nonisolated func popoverDidClose(_ notification: Notification) {
        Task { @MainActor in self.uninstallGlobalClickMonitor() }
    }

    private func showContextMenu() {
        let menu = NSMenu()
        let openSettings = NSMenuItem(title: "偏好设置…", action: #selector(openSettingsAction), keyEquivalent: ",")
        openSettings.target = self
        menu.addItem(openSettings)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出 SnapLauncher", action: #selector(quitAction), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func openSettingsAction() {
        if #available(macOS 14, *) {
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        } else {
            NSApp.sendAction(Selector(("showPreferencesWindow:")), to: nil, from: nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }
}

extension AppDelegate {
    static var shared: AppDelegate? {
        NSApp.delegate as? AppDelegate
    }
}
