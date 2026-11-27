import Darwin
import Foundation
import EjectorCore

private let usage = """
ejectorctl — 查清是谁在阻止磁盘推出

用法:
  ejectorctl list [--json]
  ejectorctl holders <挂载点> [--json]
  ejectorctl diagnose <挂载点> [--json]
  ejectorctl unmount <挂载点> [--json] [--kill] [--force]

退出码:
  0  成功（已推出 / 查询成功）
  2  被进程阻止
  3  参数错误
  4  需要管理员权限，或卷不存在
  5  执行失败
"""

private struct Options {
    var json = false
    var kill = false
    var force = false
    var positional: [String] = []
}

private struct BlockerDTO: Encodable {
    let pid: Int32
    let name: String
    let user: String
    let kind: String
    let reason: String
    let executablePath: String
    let parentPid: Int32?
    let openPaths: [String]
    let hasWriteAccess: Bool
    let isRoot: Bool
    let isKnownSystemDaemon: Bool

    init(_ blocker: Blocker) {
        pid = blocker.pid
        name = blocker.name
        user = blocker.user
        kind = blocker.kind.rawValue
        reason = blocker.reason
        executablePath = blocker.executablePath
        parentPid = blocker.parentPid
        openPaths = blocker.openPaths
        hasWriteAccess = blocker.hasWriteAccess
        isRoot = blocker.isRoot
        isKnownSystemDaemon = blocker.isKnownSystemDaemon
    }
}

private struct DiagnosisDTO: Encodable {
    let volume: MountedVolume
    let unmounted: Bool
    let diskutilExitCode: Int32
    let dissenter: Dissenter?
    let blockers: [BlockerDTO]
    let rawOutput: String?

    init(_ result: DiagnosisResult) {
        volume = result.volume
        unmounted = result.unmounted
        diskutilExitCode = result.attempt.exitCode
        dissenter = result.attempt.dissenter
        blockers = result.blockers.map(BlockerDTO.init)
        rawOutput = result.attempt.output.isEmpty ? nil : result.attempt.output
    }
}

private let encoder: JSONEncoder = {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return encoder
}()

private func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data(("错误: " + message + "\n").utf8))
    exit(code)
}

private func parseOptions(_ args: [String]) -> Options {
    var options = Options()
    for arg in args {
        switch arg {
        case "--json":
            options.json = true
        case "--kill":
            options.kill = true
        case "--force":
            options.force = true
        case "--help", "-h":
            print(usage)
            exit(0)
        default:
            if arg.hasPrefix("-") {
                fail("未知选项 \(arg)", code: 3)
            }
            options.positional.append(arg)
        }
    }
    return options
}

private func resolveVolume(_ path: String, engine: EjectorEngine) -> MountedVolume {
    let normalized = MountTable.normalize(path)
    if let match = engine.volumes().first(where: { $0.mountPoint == normalized }) {
        return match
    }
    guard let entry = MountTable.entry(for: normalized) else {
        fail("\(path) 当前没有挂载", code: 4)
    }
    return MountedVolume(
        id: normalized,
        name: (normalized as NSString).lastPathComponent,
        mountPoint: normalized,
        device: entry.device,
        fileSystemType: entry.fileSystemType,
        totalBytes: nil,
        availableBytes: nil,
        isEjectable: true,
        isRemovable: true,
        isInternal: false
    )
}

private func printDiagnosis(_ result: DiagnosisResult, json: Bool) {
    if json {
        if let data = try? encoder.encode(DiagnosisDTO(result)),
           let text = String(data: data, encoding: .utf8) {
            print(text)
        }
        return
    }

    print("卷: \(result.volume.name)  (\(result.volume.mountPoint))")
    print("结果: \(result.unmounted ? "已卸载" : "仍处于挂载状态")  (diskutil exit \(result.attempt.exitCode))")
    if let dissenter = result.attempt.dissenter {
        print("系统指认: PID \(dissenter.pid)  \(dissenter.executablePath ?? "路径未知")")
    }
    if result.blockers.isEmpty {
        if !result.unmounted {
            print("未找到占用进程；可能是 Spotlight 索引、备份服务或内核级占用。")
            if !result.attempt.output.isEmpty {
                print("diskutil 输出: \(result.attempt.output.trimmingCharacters(in: .whitespacesAndNewlines))")
            }
        }
        return
    }

    print("阻止推出的进程:")
    for blocker in result.blockers {
        let root = blocker.isRoot ? " [root]" : ""
        let write = blocker.hasWriteAccess ? " [写入中]" : ""
        print("  - \(blocker.name)\(root)  PID \(blocker.pid)  用户 \(blocker.user)\(write)")
        print("    原因: \(blocker.reason)")
        for path in blocker.openPaths.prefix(3) {
            print("    文件: \(path)")
        }
        if blocker.isKnownSystemDaemon {
            print("    提示: 系统进程，结束后可能被 launchd 立即拉起")
        }
    }
}

@main
struct EjectorCLI {
    static func main() {
        var arguments = Array(CommandLine.arguments.dropFirst())
        guard let command = arguments.first else {
            print(usage)
            exit(3)
        }
        arguments.removeFirst()

        let options = parseOptions(arguments)
        let engine = EjectorEngine()

        switch command {
        case "list":
            let volumes = engine.volumes()
            if options.json {
                if let data = try? encoder.encode(volumes), let text = String(data: data, encoding: .utf8) {
                    print(text)
                }
            } else if volumes.isEmpty {
                print("没有可推出的外部磁盘")
            } else {
                for volume in volumes {
                    let mount = volume.mountPoint
                    print("\(volume.name)\t\(mount)\t\(volume.device ?? "?")")
                }
            }
            exit(0)

        case "holders":
            guard let path = options.positional.first else {
                fail("需要挂载点路径", code: 3)
            }
            let volume = resolveVolume(path, engine: engine)
            let holders = LsofProbe.holders(onMountPoint: volume.mountPoint)
            if options.json {
                if let data = try? encoder.encode(holders), let text = String(data: data, encoding: .utf8) {
                    print(text)
                }
            } else if holders.isEmpty {
                print("没有进程持有 \(volume.mountPoint) 上的文件")
            } else {
                for holder in holders {
                    print("\(holder.pid)\t\(holder.command)\t\(holder.fileDescriptor)\t\(holder.path)")
                }
            }
            exit(0)

        case "diagnose":
            guard let path = options.positional.first else {
                fail("需要挂载点路径", code: 3)
            }
            let volume = resolveVolume(path, engine: engine)
            let result = engine.diagnose(volume)
            printDiagnosis(result, json: options.json)
            exit(result.unmounted ? 0 : 2)

        case "unmount":
            guard let path = options.positional.first else {
                fail("需要挂载点路径", code: 3)
            }
            let volume = resolveVolume(path, engine: engine)
            var result = engine.diagnose(volume)

            var rounds = 0
            while !result.unmounted && options.kill && rounds < 5 {
                let userBlockers = result.blockers.filter { !$0.isRoot }
                guard !userBlockers.isEmpty else { break }

                let pids = userBlockers.map(\.pid)
                _ = ProcessTerminator.terminate(pids, force: false)
                let survivors = ProcessTerminator.waitForExit(pids, timeout: 1.5)
                if !survivors.isEmpty {
                    _ = ProcessTerminator.terminate(survivors, force: true)
                    _ = ProcessTerminator.waitForExit(survivors, timeout: 1.5)
                }

                result = engine.diagnose(volume)
                rounds += 1
            }

            if options.kill, !result.unmounted {
                let rootBlockers = result.blockers.filter(\.isRoot)
                if !rootBlockers.isEmpty {
                    printDiagnosis(result, json: options.json)
                    fail("仍有 root 进程阻止推出，需要管理员权限；请在图形界面中授权，或手动处理。", code: 4)
                }
            }

            printDiagnosis(result, json: options.json)
            exit(result.unmounted ? 0 : 2)

        case "help", "--help", "-h":
            print(usage)
            exit(0)

        default:
            fail("未知命令 \(command)", code: 3)
        }
    }
}
