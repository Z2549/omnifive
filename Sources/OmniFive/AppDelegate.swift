import AppKit
import SwiftUI
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let defaults = UserDefaults.standard
    private let manager: ModuleManager
    private let uiModel: ControlCenterModel

    private var statusItem: NSStatusItem?
    private var controlWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    private var pendingStartWorkItem: DispatchWorkItem?

    override init() {
        self.manager = ModuleManager()
        self.uiModel = ControlCenterModel()
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupStatusItem()
        setupLoginItemPreference()

        manager.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusItemTooltip()
            }
            .store(in: &cancellables)

        let isFirstLaunch = !defaults.bool(forKey: "didFirstLaunch")
        if isFirstLaunch {
            defaults.set(true, forKey: "didFirstLaunch")
        }

        // 让旧版独立应用先退出（释放热键、菜单栏与端口），并清理上次宿主异常退出可能遗留的模块进程，再按配置拉起模块。
        LegacyMigration.terminateRunningLegacyApps { [weak self] in
            guard let self else { return }
            for module in self.manager.modules {
                if let bundleURL = module.bundleURL {
                    ProcessLauncher.terminateProcesses(forBundleURL: bundleURL, gracePeriod: 0.4)
                }
            }
            self.manager.startEnabledModules()

            if isFirstLaunch {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
                    self?.openControlCenter()
                }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        uiModel.stopPolling()
        manager.terminateAllProcesses()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openControlCenter()
        }
        return true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    // MARK: - 菜单栏

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let symbol = NSImage(
                systemSymbolName: "circle.hexagongrid.fill",
                accessibilityDescription: "OmniFive"
            )
            let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            let image = symbol?.withSymbolConfiguration(configuration)
            image?.isTemplate = true
            button.image = image
            button.toolTip = "OmniFive"
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        updateStatusItemTooltip()
    }

    private func updateStatusItemTooltip() {
        guard let button = statusItem?.button else { return }
        let hostMB = SystemMetrics.formatBytes(SystemMetrics.hostFootprintBytes())
        button.toolTip = "OmniFive · 运行中 \(manager.runningCount)/\(manager.modules.count) · 模块 \(SystemMetrics.formatBytes(manager.totalModuleBytes)) · 宿主 \(hostMB)"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        manager.refreshStats()

        let header = NSMenuItem(
            title: "OmniFive · 运行中 \(manager.runningCount)/\(manager.modules.count) · 模块内存 \(SystemMetrics.formatBytes(manager.totalModuleBytes))",
            action: nil,
            keyEquivalent: ""
        )
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        for module in manager.modules {
            let suffix: String
            switch module.state {
            case .running:
                suffix = module.isBuiltIn ? " · 运行中（内嵌）" : " · 运行中 · \(module.memoryText)"
            case .starting:
                suffix = " · 启动中…"
            case .stopping:
                suffix = " · 正在关闭…"
            case .stopped:
                suffix = module.enabled ? " · 待启动" : " · 已关闭"
            case .failed(let reason):
                suffix = " · \(reason)"
            }
            let item = NSMenuItem(
                title: "\(module.title)（\(module.alias)）\(suffix)",
                action: #selector(toggleModuleFromMenu(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = module.id
            item.state = module.enabled ? .on : .off
            item.isEnabled = module.isAvailable
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let open = NSMenuItem(
            title: "打开控制中心…",
            action: #selector(openControlCenterFromMenu),
            keyEquivalent: ","
        )
        open.target = self
        menu.addItem(open)

        let startAll = NSMenuItem(
            title: "全部开启",
            action: #selector(startAllFromMenu),
            keyEquivalent: ""
        )
        startAll.target = self
        startAll.isEnabled = manager.modules.contains { $0.isAvailable && !$0.enabled }
        menu.addItem(startAll)

        let stopAll = NSMenuItem(
            title: "全部关闭",
            action: #selector(stopAllFromMenu),
            keyEquivalent: ""
        )
        stopAll.target = self
        stopAll.isEnabled = manager.modules.contains { $0.enabled || $0.state.isRunning || $0.state.isStopping }
        menu.addItem(stopAll)

        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: "退出 OmniFive",
            action: #selector(quitFromMenu),
            keyEquivalent: "q"
        )
        quit.target = self
        menu.addItem(quit)
    }

    @objc private func toggleModuleFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let module = manager.module(withID: id) else { return }
        manager.toggle(module)
    }

    @objc private func openControlCenterFromMenu() {
        openControlCenter()
    }

    @objc private func startAllFromMenu() {
        manager.startAll()
    }

    @objc private func stopAllFromMenu() {
        manager.stopAll()
    }

    @objc private func quitFromMenu() {
        NSApp.terminate(nil)
    }

    // MARK: - 控制中心窗口

    private func openControlCenter() {
        if controlWindow == nil {
            let view = ControlCenterView(manager: manager, model: uiModel)
            let hosting = NSHostingController(rootView: view)
            let window = NSWindow(contentViewController: hosting)
            window.title = "OmniFive 控制中心"
            window.styleMask = [.titled, .closable, .miniaturizable]
            // ARC 下不要开启 isReleasedWhenClosed，否则关闭窗口时会过度释放导致宿主崩溃。
            window.isReleasedWhenClosed = false
            window.center()
            window.delegate = self
            controlWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        controlWindow?.makeKeyAndOrderFront(nil)
        uiModel.attach(manager)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window == controlWindow else { return }
        uiModel.attach(manager)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window == controlWindow else { return }
        uiModel.stopPolling()
        // 清空内容视图并释放窗口引用，让宿主回到仅菜单栏的轻量常驻状态。
        window.contentViewController = nil
        controlWindow = nil
        // 交还 SwiftUI 视图渲染产生的空闲堆页，尽量把常驻内存压回基线。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            malloc_zone_pressure_relief(nil, 0)
        }
    }

    // MARK: - 开机自启动

    private func setupLoginItemPreference() {
        if defaults.object(forKey: "launchAtLogin") == nil {
            defaults.set(true, forKey: "launchAtLogin")
        }
        let wantsLogin = defaults.bool(forKey: "launchAtLogin")
        let current = LoginItem.isEnabled
        if wantsLogin != current {
            _ = LoginItem.setEnabled(wantsLogin)
        }
    }
}