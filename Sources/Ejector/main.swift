import AppKit
import EjectorCore

L10n.resolveCommandLine()

// 开发/自检用：在打包好的 App 里读写登录项状态后立即退出。
if let index = CommandLine.arguments.firstIndex(of: "--login-item") {
    let action = CommandLine.arguments.count > index + 1 ? CommandLine.arguments[index + 1] : "status"
    switch action {
    case "status":
        print("login-item: \(String(describing: LoginItem.state()))")
    case "on", "off":
        print("login-item: \(String(describing: LoginItem.setEnabled(action == "on")))")
    default:
        print("usage: --login-item status|on|off")
        exit(3)
    }
    exit(0)
}

if SnapshotMode.runIfRequested() {
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)

if CommandLine.arguments.contains("--popup-menu") {
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
        NSApp.activate(ignoringOtherApps: true)
        (NSApp.delegate as? AppDelegate)?.popUpMenuForDebug()
    }
}

app.run()
