import Foundation

/// A process that prevents the volume from being unmounted, merged from the
/// DiskArbitration dissenter and the open-file listing.
public struct Blocker: Identifiable, Equatable, Codable {
    public enum Kind: String, Codable {
        case openFile
        case workingDirectory
        case diskArbitrationDissent
    }

    public var id: String { "\(pid)" }
    public let pid: Int32
    public let name: String
    public let user: String
    public let executablePath: String
    public let parentPid: Int32?
    public let kind: Kind
    public let openPaths: [String]
    public let hasWriteAccess: Bool
    public let isRoot: Bool

    public init(
        pid: Int32,
        name: String,
        user: String,
        executablePath: String,
        parentPid: Int32?,
        kind: Kind,
        openPaths: [String],
        hasWriteAccess: Bool,
        isRoot: Bool
    ) {
        self.pid = pid
        self.name = name
        self.user = user
        self.executablePath = executablePath
        self.parentPid = parentPid
        self.kind = kind
        self.openPaths = openPaths
        self.hasWriteAccess = hasWriteAccess
        self.isRoot = isRoot
    }

    public var reason: String {
        switch kind {
        case .workingDirectory:
            return L10n.t("工作目录位于该磁盘", "Working directory is on this disk")
        case .openFile:
            return hasWriteAccess
                ? L10n.t("正在写入该磁盘上的文件", "Writing a file on this disk")
                : L10n.t("正在读取该磁盘上的文件", "Reading a file on this disk")
        case .diskArbitrationDissent:
            return L10n.t(
                "向系统声明正在使用该磁盘（Disk Arbitration）",
                "Holds a Disk Arbitration claim on this disk"
            )
        }
    }

    public var isKnownSystemDaemon: Bool {
        KnownDaemons.contains(name)
    }
}

public enum KnownDaemons {
    /// Daemons that macOS relaunches or that cannot be fixed by killing them.
    /// The UI calls this out instead of pretending the kill solved the problem.
    public static let names: Set<String> = [
        "mds", "mds_stores", "mdworker", "mdworker_shared", "mdsync",
        "fseventsd", "backupd", "backupd-helper", "photoanalysisd",
        "photolibraryd", "kernel_task", "launchd",
    ]

    public static func contains(_ name: String) -> Bool {
        names.contains(name.lowercased())
    }
}

public enum BlockerBuilder {
    /// Merges the dissenter (authoritative: the kernel/DA said this process blocked
    /// the unmount) with every process holding files on the volume (explanatory: what
    /// it is doing).
    public static func build(
        dissenter: Dissenter?,
        holders: [OpenFileHolder],
        snapshots: [Int32: ProcessSnapshot]
    ) -> [Blocker] {
        var grouped: [Int32: [OpenFileHolder]] = [:]
        for holder in holders {
            grouped[holder.pid, default: []].append(holder)
        }

        var pids = Set(grouped.keys)
        if let dissenter {
            pids.insert(dissenter.pid)
        }

        var blockers: [Blocker] = []
        for pid in pids {
            let files = grouped[pid] ?? []
            let snapshot = snapshots[pid]

            let name: String
            if let snapshot, !snapshot.displayName.isEmpty {
                name = snapshot.displayName
            } else if let path = dissenter?.executablePath, !path.isEmpty {
                name = ProcessInspector.displayName(for: path)
            } else if let first = files.first, !first.command.isEmpty {
                name = first.command
            } else {
                name = "PID \(pid)"
            }

            let executablePath = snapshot?.executablePath
                ?? dissenter?.executablePath
                ?? files.first?.path
                ?? ""

            let user = snapshot?.user ?? (files.contains { $0.uid == 0 } ? "root" : "unknown")
            let isRoot = user == "root" || files.contains { $0.uid == 0 }

            let isWorkingDirectory = files.contains {
                $0.fileDescriptor.lowercased() == "cwd"
            }
            let hasWrite = files.contains {
                let mode = ($0.accessMode ?? "").lowercased()
                return mode.contains("w") || mode == "u"
            }

            let kind: Blocker.Kind
            if files.isEmpty {
                kind = .diskArbitrationDissent
            } else if isWorkingDirectory {
                kind = .workingDirectory
            } else {
                kind = .openFile
            }

            let paths = Array(Set(files.map(\.path))).sorted()

            blockers.append(
                Blocker(
                    pid: pid,
                    name: name,
                    user: user,
                    executablePath: executablePath,
                    parentPid: snapshot?.parentPid ?? dissenter?.parentPid,
                    kind: kind,
                    openPaths: paths,
                    hasWriteAccess: hasWrite,
                    isRoot: isRoot
                )
            )
        }

        return blockers.sorted {
            if $0.isRoot != $1.isRoot { return $0.isRoot }
            let byName = $0.name.localizedStandardCompare($1.name)
            if byName != .orderedSame { return byName == .orderedAscending }
            return $0.pid < $1.pid
        }
    }
}
