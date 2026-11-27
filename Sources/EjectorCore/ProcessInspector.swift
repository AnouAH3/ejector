import Darwin
import Foundation

public struct ProcessSnapshot: Equatable {
    public let pid: Int32
    public let parentPid: Int32?
    public let user: String
    public let executablePath: String
    public let arguments: String
    public let displayName: String

    public init(
        pid: Int32,
        parentPid: Int32?,
        user: String,
        executablePath: String,
        arguments: String,
        displayName: String
    ) {
        self.pid = pid
        self.parentPid = parentPid
        self.user = user
        self.executablePath = executablePath
        self.arguments = arguments
        self.displayName = displayName
    }
}

public enum ProcessInspector {
    public static func snapshot(pid: Int32, runner: CommandRunning = ProcessCommandRunner()) -> ProcessSnapshot? {
        guard pid > 0 else { return nil }
        guard let result = try? runner.run(
            "/bin/ps",
            ["-o", "pid=,ppid=,user=,command=", "-p", "\(pid)"],
            timeout: 5
        ), result.succeeded else {
            return nil
        }

        let line = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return nil }

        let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
        guard parts.count >= 4, let parsedPid = Int32(parts[0]) else { return nil }

        let parentPid = Int32(parts[1])
        let user = String(parts[2])
        let command = String(parts[3])
        let executable = executablePath(pid: pid) ?? command.split(separator: " ").first.map(String.init) ?? ""

        return ProcessSnapshot(
            pid: parsedPid,
            parentPid: parentPid,
            user: user,
            executablePath: executable,
            arguments: command,
            displayName: displayName(for: executable)
        )
    }

    public static func isAlive(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        if kill(pid, 0) == 0 { return true }
        return errno == EPERM
    }

    /// Full executable path, including for processes whose `ps` `comm` is truncated.
    public static func executablePath(pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = buffer.withUnsafeMutableBufferPointer { pointer -> Int32 in
            guard let base = pointer.baseAddress else { return 0 }
            return proc_pidpath(pid, base, UInt32(pointer.count))
        }
        guard length > 0 else { return nil }
        return String(cString: buffer)
    }

    static func displayName(for executable: String) -> String {
        let components = executable.split(separator: "/").map(String.init)
        if let appIndex = components.firstIndex(where: { $0.hasSuffix(".app") }) {
            return String(components[appIndex].dropLast(4))
        }
        return components.last ?? executable
    }
}
