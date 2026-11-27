import AppKit
import EjectorCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let engine = EjectorEngine()
    private var inspectors: [InspectWindowController] = []
    private var backdropWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "eject", accessibilityDescription: "Ejector")
            image?.isTemplate = true
            button.image = image
            button.toolTip = L10n.t("Ejector — 查清谁在占用外置磁盘", "Ejector — see what is using your external disk")
        }

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        rebuild(menu)

        if UserDefaults.standard.bool(forKey: Self.dockIconPreferenceKey) {
            NSApp.setActivationPolicy(.regular)
        }

        if CommandLine.arguments.contains("--demo-window") {
            showDemoWindow()
        }
    }

    private func rebuild(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false

        let volumes = engine.volumes()
        if volumes.isEmpty {
            let empty = NSMenuItem(title: L10n.t("没有可推出的外部磁盘", "No ejectable external disks"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }

        for volume in volumes {
            let item = NSMenuItem(title: volume.name, action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: "externaldrive", accessibilityDescription: nil)

            let submenu = NSMenu(title: volume.name)
            let inspect = NSMenuItem(title: L10n.t("查清占用并推出…", "Inspect & eject…"), action: #selector(openInspector(_:)), keyEquivalent: "")
            inspect.target = self
            inspect.representedObject = volume
            submenu.addItem(inspect)

            let fix = NSMenuItem(title: L10n.t("一键修复并推出", "Fix & eject"), action: #selector(fixAndEject(_:)), keyEquivalent: "")
            fix.target = self
            fix.representedObject = volume
            submenu.addItem(fix)

            let path = NSMenuItem(title: volume.mountPoint, action: nil, keyEquivalent: "")
            path.isEnabled = false
            submenu.addItem(path)

            item.submenu = submenu
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let loginState = LoginItem.state()
        let login = NSMenuItem(
            title: L10n.t("开机启动", "Launch at login"),
            action: #selector(toggleLoginItem(_:)),
            keyEquivalent: ""
        )
        login.target = self
        login.state = loginState == .enabled ? .on : .off
        login.isEnabled = loginState != .unsupported
        if loginState == .requiresApproval {
            login.title = L10n.t("开机启动（需在系统设置中允许）", "Launch at login (approve in Settings)")
        }
        menu.addItem(login)

        let dock = NSMenuItem(
            title: L10n.t("在 Dock 中显示图标", "Show icon in Dock"),
            action: #selector(toggleDockIcon(_:)),
            keyEquivalent: ""
        )
        dock.target = self
        dock.state = UserDefaults.standard.bool(forKey: Self.dockIconPreferenceKey) ? .on : .off
        menu.addItem(dock)

        let refresh = NSMenuItem(title: L10n.t("刷新磁盘列表", "Refresh disk list"), action: #selector(refreshMenu), keyEquivalent: "r")
        refresh.target = self
        refresh.isEnabled = true
        menu.addItem(refresh)

        let quit = NSMenuItem(title: L10n.t("退出 Ejector", "Quit Ejector"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        quit.isEnabled = true
        menu.addItem(quit)
    }

    @objc private func refreshMenu() {
        if let menu = statusItem.menu { rebuild(menu) }
    }

    @objc private func openInspector(_ sender: NSMenuItem) {
        guard let volume = sender.representedObject as? MountedVolume else { return }
        showInspector(for: volume, autoRepair: false)
    }

    @objc private func fixAndEject(_ sender: NSMenuItem) {
        guard let volume = sender.representedObject as? MountedVolume else { return }
        showInspector(for: volume, autoRepair: true)
    }

    private func showInspector(for volume: MountedVolume, autoRepair: Bool) {
        NSApp.activate(ignoringOtherApps: true)

        if let existing = inspectors.first(where: { $0.volume.mountPoint == volume.mountPoint }) {
            existing.showWindow(nil)
            existing.window?.makeKeyAndOrderFront(nil)
            if autoRepair {
                existing.startRepair(confirmSystemServices: true)
            }
            return
        }

        let controller = InspectWindowController(volume: volume, engine: engine, autoRepair: autoRepair)
        controller.onClose = { [weak self] in
            self?.inspectors.removeAll { $0 === controller }
        }
        inspectors.append(controller)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Preferences

    static let dockIconPreferenceKey = "showDockIcon"

    @objc private func toggleDockIcon(_ sender: NSMenuItem) {
        let enabled = !UserDefaults.standard.bool(forKey: Self.dockIconPreferenceKey)
        UserDefaults.standard.set(enabled, forKey: Self.dockIconPreferenceKey)
        NSApp.setActivationPolicy(enabled ? .regular : .accessory)
        if let menu = statusItem.menu { rebuild(menu) }
    }

    @objc private func toggleLoginItem(_ sender: NSMenuItem) {
        let enable = LoginItem.state() != .enabled
        let state = LoginItem.setEnabled(enable)

        switch state {
        case .failed(let message):
            presentAlert(
                title: L10n.t("无法更新开机启动", "Could not update launch at login"),
                message: message
            )
        case .requiresApproval:
            presentAlert(
                title: L10n.t("需要在系统设置中允许", "Approval needed"),
                message: L10n.t(
                    "打开 系统设置 → 通用 → 登录项，允许 Ejector 在登录时打开。",
                    "Open System Settings → General → Login Items and allow Ejector to open at login."
                )
            )
        case .unsupported:
            presentAlert(
                title: L10n.t("请从应用程序文件夹运行", "Run the packaged app"),
                message: L10n.t(
                    "开机启动只对安装后的 Ejector.app 生效。",
                    "Launch at login only works for the packaged Ejector.app."
                )
            )
        default:
            break
        }

        if let menu = statusItem.menu { rebuild(menu) }
    }

    private func presentAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: L10n.t("好", "OK"))
        alert.runModal()
    }

    /// 开发期截图用：把示例诊断结果放进真实窗口并打印窗口号，方便外部
    /// `screencapture -l <id>` 拿到带标题栏的整窗截图。
    private func showDemoWindow() {
        let volume = SnapshotMode.demoVolume()
        NSApp.setActivationPolicy(.regular)
        installDemoMenuBar()
        let backdrop = makeBackdropWindow()
        backdropWindow = backdrop

        let controller = InspectWindowController(volume: volume, engine: engine, autoDiagnose: false)
        controller.showSnapshot(SnapshotMode.demoResult(for: volume))
        controller.window?.appearance = NSAppearance(named: .darkAqua)
        controller.window?.level = NSWindow.Level(rawValue: 22)
        inspectors.append(controller)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if let number = controller.window?.windowNumber {
            print("WINDOW_ID=\(number)")
            fflush(stdout)
        }
    }

    /// Screenshot mode only: give the accessory app a small, localized menu bar
    /// so the captured screen does not show another app's menus.
    private func installDemoMenuBar() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(
            title: L10n.t("关于 Ejector", "About Ejector"),
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        ))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(
            title: L10n.t("隐藏 Ejector", "Hide Ejector"),
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        ))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(
            title: L10n.t("退出 Ejector", "Quit Ejector"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        ))
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: L10n.t("编辑", "Edit"))
        editMenu.addItem(NSMenuItem(title: L10n.t("拷贝", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: L10n.t("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = editMenu

        let windowItem = NSMenuItem()
        mainMenu.addItem(windowItem)
        let windowMenu = NSMenu(title: L10n.t("窗口", "Window"))
        windowMenu.addItem(NSMenuItem(
            title: L10n.t("最小化", "Minimize"),
            action: #selector(NSWindow.performMiniaturize(_:)),
            keyEquivalent: "m"
        ))
        windowMenu.addItem(NSMenuItem(
            title: L10n.t("前置全部窗口", "Bring All to Front"),
            action: #selector(NSApplication.arrangeInFront(_:)),
            keyEquivalent: ""
        ))
        windowItem.submenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    /// A full-screen dark surface behind the demo window. It makes a real
    /// `screencapture` shot show the menu bar + the app without exposing any
    /// other window on the user's desktop.
    private func makeBackdropWindow() -> NSWindow {
        let frame = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1512, height: 982)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = true
        window.backgroundColor = .black
        window.level = NSWindow.Level(rawValue: 21)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.contentView = BackdropView(frame: frame)
        window.orderFrontRegardless()
        return window
    }

    /// 仅用于开发期验证菜单渲染：像用户点击一样弹出状态栏菜单。
    func popUpMenuForDebug() {
        NSApp.activate(ignoringOtherApps: true)
        if let button = statusItem.button {
            button.window?.makeKey()
            button.performClick(nil)
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        rebuild(menu)
    }
}

/// Dark desktop-like gradient used only by the screenshot mode.
final class BackdropView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let top = NSColor(srgbRed: 0.11, green: 0.14, blue: 0.20, alpha: 1)
        let bottom = NSColor(srgbRed: 0.04, green: 0.045, blue: 0.06, alpha: 1)
        NSGradient(starting: top, ending: bottom)?.draw(in: bounds, angle: -90)
    }
}
