import Darwin
import Foundation

public struct CommandResult {
    public let executable: String
    public let arguments: [String]
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(executable: String, arguments: [String], exitCode: Int32, stdout: String, stderr: String) {
        self.executable = executable
        self.arguments = arguments
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }

    public var succeeded: Bool { exitCode == 0 }

    public var combinedOutput: String {
        if stderr.isEmpty { return stdout }
        if stdout.isEmpty { return stderr }
        return stdout + "\n" + stderr
    }
}

public protocol CommandRunning {
    func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) throws -> CommandResult
}

public extension CommandRunning {
    func run(_ executable: String, _ arguments: [String]) throws -> CommandResult {
        try run(executable, arguments, timeout: 30)
    }
}

public enum CommandError: Error, CustomStringConvertible {
    case launchFailed(String)
    case timedOut(executable: String, seconds: TimeInterval)

    public var description: String {
        switch self {
        case .launchFailed(let message):
            return "无法启动进程：\(message)"
        case .timedOut(let executable, let seconds):
            return "\(executable) 超过 \(Int(seconds)) 秒未返回"
        }
    }
}

/// Runs a short-lived binary and captures stdout/stderr.
///
/// All calls used by Ejector are scoped and fast (`diskutil`, a mount-point-scoped
/// `lsof`, `ps`). The timeout exists so a wedged helper can never freeze the UI.
public struct ProcessCommandRunner: CommandRunning {
    public init() {}

    public func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) throws -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            throw CommandError.launchFailed("\(executable): \(error.localizedDescription)")
        }

        let stdoutBox = DataBox()
        let stderrBox = DataBox()
        let group = DispatchGroup()

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stdoutBox.set(stdoutPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stderrBox.set(stderrPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }

        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            usleep(20_000)
        }

        let timedOut = process.isRunning
        if timedOut {
            process.terminate()
            usleep(120_000)
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
        }
        process.waitUntilExit()
        _ = group.wait(timeout: .now() + 2)

        let stdout = String(data: stdoutBox.value, encoding: .utf8) ?? ""
        let stderr = String(data: stderrBox.value, encoding: .utf8) ?? ""

        if timedOut {
            throw CommandError.timedOut(executable: executable, seconds: timeout)
        }

        return CommandResult(
            executable: executable,
            arguments: arguments,
            exitCode: process.terminationStatus,
            stdout: stdout,
            stderr: stderr
        )
    }
}

private final class DataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = Data()

    func set(_ data: Data) {
        lock.lock()
        stored = data
        lock.unlock()
    }

    var value: Data {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}
