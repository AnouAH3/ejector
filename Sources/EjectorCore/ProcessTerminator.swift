import Darwin
import Foundation

public enum TerminationError: Equatable, CustomStringConvertible {
    case notFound
    case notPermitted
    case cancelled
    case failed(String)

    public var description: String {
        switch self {
        case .notFound:
            return L10n.t("进程已经退出", "The process already exited")
        case .notPermitted:
            return L10n.t(
                "没有权限结束该进程（需要管理员授权）",
                "Not permitted to quit this process (needs administrator approval)"
            )
        case .cancelled:
            return L10n.t("已取消管理员授权", "Administrator approval was cancelled")
        case .failed(let message):
            return message
        }
    }
}

public struct TerminationOutcome {
    public let pid: Int32
    public let error: TerminationError?

    public init(pid: Int32, error: TerminationError?) {
        self.pid = pid
        self.error = error
    }

    public var succeeded: Bool { error == nil }
}

public enum ProcessTerminator {
    /// Sends SIGTERM (or SIGKILL with `force`) to processes owned by the current user.
    public static func terminate(_ pids: [Int32], force: Bool) -> [TerminationOutcome] {
        let signal = force ? SIGKILL : SIGTERM
        return pids.map { pid in
            guard pid > 0 else { return TerminationOutcome(pid: pid, error: .notFound) }
            if kill(pid, signal) == 0 {
                return TerminationOutcome(pid: pid, error: nil)
            }
            switch errno {
            case ESRCH:
                return TerminationOutcome(pid: pid, error: .notFound)
            case EPERM:
                return TerminationOutcome(pid: pid, error: .notPermitted)
            default:
                return TerminationOutcome(pid: pid, error: .failed(String(cString: strerror(errno))))
            }
        }
    }

    /// Asks for administrator authorization once, then signals every PID as root.
    ///
    /// Uses `osascript`'s `with administrator privileges`: the system password sheet,
    /// no installed helper, no extra signing requirement. One prompt per batch.
    public static func terminateAsRoot(_ pids: [Int32], force: Bool) -> [TerminationOutcome] {
        guard !pids.isEmpty else { return [] }
        let signalName = force ? "KILL" : "TERM"
        let pidList = pids.map(String.init).joined(separator: " ")
        let script = "do shell script \"/bin/kill -s \(signalName) \(pidList)\" with administrator privileges"

        guard let result = try? ProcessCommandRunner().run(
            "/usr/bin/osascript",
            ["-e", script],
            timeout: 120
        ) else {
            return pids.map { TerminationOutcome(pid: $0, error: .failed("无法启动管理员授权窗口")) }
        }

        if result.succeeded {
            return pids.map { TerminationOutcome(pid: $0, error: nil) }
        }

        let stderr = result.stderr
        let combined = stderr.isEmpty ? result.stdout : stderr
        if combined.contains("-128") || combined.contains("User canceled") || combined.contains("用户已取消") {
            return pids.map { TerminationOutcome(pid: $0, error: .cancelled) }
        }
        return pids.map { TerminationOutcome(pid: $0, error: .failed(combined.trimmingCharacters(in: .whitespacesAndNewlines))) }
    }

    /// Polls until all PIDs are gone or `timeout` elapses. Returns the survivors.
    @discardableResult
    public static func waitForExit(_ pids: [Int32], timeout: TimeInterval) -> [Int32] {
        let deadline = Date().addingTimeInterval(timeout)
        var surviving = pids
        while Date() < deadline {
            surviving = surviving.filter { ProcessInspector.isAlive($0) }
            if surviving.isEmpty { return [] }
            usleep(100_000)
        }
        return surviving
    }
}
