import AppKit
import EjectorCore

L10n.resolveCommandLine()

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
