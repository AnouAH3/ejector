import Foundation

/// One open file (or working directory) on the volume, attributed to a process.
public struct OpenFileHolder: Identifiable, Equatable, Codable {
    public var id: String { "\(pid)-\(fileDescriptor)-\(path)" }
    public let pid: Int32
    public let command: String
    public let uid: Int32
    public let fileDescriptor: String
    public let accessMode: String?
    public let fileType: String?
    public let path: String

    public init(
        pid: Int32,
        command: String,
        uid: Int32,
        fileDescriptor: String,
        accessMode: String?,
        fileType: String?,
        path: String
    ) {
        self.pid = pid
        self.command = command
        self.uid = uid
        self.fileDescriptor = fileDescriptor
        self.accessMode = accessMode
        self.fileType = fileType
        self.path = path
    }
}

public enum LsofProbe {
    /// Lists processes holding files on `mountPoint`.
    ///
    /// Always scoped with the mount point: an unscoped `lsof` walks every process on
    /// the machine and was observed taking longer than 60 seconds.
    public static func holders(
        onMountPoint mountPoint: String,
        runner: CommandRunning = ProcessCommandRunner()
    ) -> [OpenFileHolder] {
        guard let result = try? runner.run(
            "/usr/sbin/lsof",
            ["-n", "-P", "-F", "pcuftan", "--", mountPoint],
            timeout: 20
        ) else { return [] }
        guard result.succeeded || !result.stdout.isEmpty else { return [] }
        return LsofOutputParser.parse(result.stdout)
    }
}

public enum LsofOutputParser {
    /// Parses `lsof -F pcuftan` output.
    ///
    /// `-F` emits one field per line, prefixed by its field letter. A `p` line starts a
    /// process record; an `f` line starts a file record inside it.
    public static func parse(_ output: String) -> [OpenFileHolder] {
        var holders: [OpenFileHolder] = []

        var currentPid: Int32?
        var currentCommand = ""
        var currentUid: Int32 = 0

        var currentFD: String?
        var currentAccess: String?
        var currentType: String?
        var currentPath: String?

        func flushFile() {
            guard let pid = currentPid, let fd = currentFD, let path = currentPath, !path.isEmpty else {
                currentFD = nil
                currentAccess = nil
                currentType = nil
                currentPath = nil
                return
            }
            holders.append(
                OpenFileHolder(
                    pid: pid,
                    command: currentCommand,
                    uid: currentUid,
                    fileDescriptor: fd,
                    accessMode: currentAccess,
                    fileType: currentType,
                    path: path
                )
            )
            currentFD = nil
            currentAccess = nil
            currentType = nil
            currentPath = nil
        }

        for rawLine in output.split(whereSeparator: \.isNewline) {
            guard let letter = rawLine.first else { continue }
            let value = String(rawLine.dropFirst())
            switch letter {
            case "p":
                flushFile()
                currentPid = Int32(value)
                currentCommand = ""
                currentUid = 0
            case "c":
                currentCommand = value
            case "u":
                currentUid = Int32(value) ?? 0
            case "f":
                flushFile()
                currentFD = value
            case "a":
                let trimmed = value.trimmingCharacters(in: .whitespaces)
                currentAccess = trimmed.isEmpty ? nil : trimmed
            case "t":
                currentType = value
            case "n":
                currentPath = value
            default:
                continue
            }
        }
        flushFile()
        return holders
    }
}
