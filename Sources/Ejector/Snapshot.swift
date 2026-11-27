import AppKit
import EjectorCore

/// 开发期 UI 快照：用示例数据把占用窗口渲染成 PNG，便于在没有 Xcode 预览的情况下
/// 检查布局。只在显式传入 `--snapshot` 时运行，不参与正常启动。
enum SnapshotMode {
    static func runIfRequested() -> Bool {
        guard CommandLine.arguments.contains("--snapshot") else { return false }
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let volume = demoVolume()

        let controller = InspectWindowController(volume: volume, engine: EjectorEngine(), autoDiagnose: false)
        controller.showSnapshot(demoResult(for: volume))

        guard let window = controller.window, let content = window.contentView else {
            FileHandle.standardError.write(Data("无法创建窗口\n".utf8))
            exit(1)
        }
        window.appearance = NSAppearance(named: .darkAqua)
        content.wantsLayer = true
        // `NSColor.windowBackgroundColor.cgColor` resolves without an appearance
        // context (i.e. light), which produced white-on-white snapshots; use an
        // explicit dark surface instead.
        content.layer?.backgroundColor = NSColor(
            srgbRed: 0.12, green: 0.12, blue: 0.125, alpha: 1
        ).cgColor

        window.orderFrontRegardless()
        content.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))

        let bounds = content.bounds
        guard let rep = content.bitmapImageRepForCachingDisplay(in: bounds) else {
            FileHandle.standardError.write(Data("无法创建位图\n".utf8))
            exit(1)
        }
        content.cacheDisplay(in: bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            FileHandle.standardError.write(Data("无法编码 PNG\n".utf8))
            exit(1)
        }

        let path = CommandLine.arguments.first(where: { $0.hasSuffix(".png") }) ?? "/tmp/ejector-window.png"
        do {
            try png.write(to: URL(fileURLWithPath: path))
            print("snapshot: \(path)")
        } catch {
            FileHandle.standardError.write(Data("写入失败: \(error)\n".utf8))
            exit(1)
        }
        exit(0)
    }

    static func demoVolume() -> MountedVolume {
        MountedVolume(
            id: "/Volumes/Samsung T7",
            name: "Samsung T7",
            mountPoint: "/Volumes/Samsung T7",
            device: "/dev/disk7s1",
            fileSystemType: "apfs",
            totalBytes: 2_000_398_893_056,
            availableBytes: 1_000_651_309_056,
            isEjectable: false,
            isRemovable: false,
            isInternal: false
        )
    }

    static func demoResult(for volume: MountedVolume) -> DiagnosisResult {
        let dissenter = Dissenter(
            pid: 65841,
            executablePath: "/System/Library/Frameworks/QuickLookUI.framework/Versions/A/Resources/QuickLookUIService",
            parentPid: 1,
            parentExecutablePath: "/sbin/launchd"
        )
        let attempt = UnmountAttempt(
            volumeName: volume.name,
            mountPoint: volume.mountPoint,
            exitCode: 1,
            output: "Volume Samsung T7 on disk7s1 failed to unmount: dissented by PID 65841",
            dissenter: dissenter,
            isMountedAfter: true
        )
        let blockers = [
            Blocker(
                pid: 65841,
                name: "QuickLookUIService",
                user: "zihanwang",
                executablePath: "/System/Library/Frameworks/QuickLookUI.framework/Versions/A/Resources/QuickLookUIService",
                parentPid: 1,
                kind: .openFile,
                openPaths: ["/Volumes/Samsung T7/.Trashes/501/file000425.jpg"],
                hasWriteAccess: false,
                isRoot: false
            ),
            Blocker(
                pid: 892,
                name: "Pages",
                user: "zihanwang",
                executablePath: "/Applications/Pages.app/Contents/MacOS/Pages",
                parentPid: 1,
                kind: .openFile,
                openPaths: [L10n.t("/Volumes/Samsung T7/季度报告.pages", "/Volumes/Samsung T7/Q3 report.pages")],
                hasWriteAccess: true,
                isRoot: false
            ),
            Blocker(
                pid: 780,
                name: "mds",
                user: "root",
                executablePath: "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/Support/mds",
                parentPid: 1,
                kind: .diskArbitrationDissent,
                openPaths: [],
                hasWriteAccess: false,
                isRoot: true
            ),
        ]
        return DiagnosisResult(volume: volume, attempt: attempt, blockers: blockers)
    }
}
