import Darwin
import Foundation

/// One mounted filesystem, as reported by `getmntinfo`.
public struct MountEntry: Equatable {
    public let mountPoint: String
    public let device: String
    public let fileSystemType: String

    public init(mountPoint: String, device: String, fileSystemType: String) {
        self.mountPoint = mountPoint
        self.device = device
        self.fileSystemType = fileSystemType
    }
}

/// Injectable mount state, so the engine can be tested without touching real disks.
public protocol MountStateProviding {
    func entries() -> [MountEntry]
    func isMounted(_ mountPoint: String) -> Bool
}

public struct SystemMountState: MountStateProviding {
    public init() {}

    public func entries() -> [MountEntry] {
        MountTable.entries()
    }

    public func isMounted(_ mountPoint: String) -> Bool {
        MountTable.isMounted(mountPoint)
    }
}

public enum MountTable {
    /// Snapshot of every mounted filesystem.
    ///
    /// Uses `getmntinfo` instead of parsing `mount(8)` output: no subprocess, no locale
    /// dependence, and it is the same data the kernel gives `statfs(2)`.
    public static func entries() -> [MountEntry] {
        var pointer: UnsafeMutablePointer<statfs>?
        let count = getmntinfo(&pointer, MNT_NOWAIT)
        guard count > 0, let base = pointer else { return [] }

        var result: [MountEntry] = []
        result.reserveCapacity(Int(count))
        for index in 0..<Int(count) {
            var entry = base[index]
            let mountPoint = string(from: &entry.f_mntonname, capacity: Int(MAXPATHLEN))
            let device = string(from: &entry.f_mntfromname, capacity: Int(MAXPATHLEN))
            let fileSystemType = string(from: &entry.f_fstypename, capacity: Int(MFSTYPENAMELEN))
            result.append(
                MountEntry(
                    mountPoint: normalize(mountPoint),
                    device: device,
                    fileSystemType: fileSystemType
                )
            )
        }
        return result
    }

    /// Whether `mountPoint` is currently an active mount.
    ///
    /// This is deliberately based on the mount table rather than the exit code of
    /// `diskutil unmount`: in practice `diskutil` can report failure while the volume
    /// has in fact already been unmounted (observed on macOS 27 during development).
    public static func isMounted(_ mountPoint: String) -> Bool {
        let target = normalize(mountPoint)
        return entries().contains { $0.mountPoint == target }
    }

    public static func entry(for mountPoint: String) -> MountEntry? {
        let target = normalize(mountPoint)
        return entries().first { $0.mountPoint == target }
    }

    public static func normalize(_ path: String) -> String {
        guard !path.isEmpty else { return path }
        if path == "/" { return "/" }
        var result = path
        while result.count > 1 && result.hasSuffix("/") {
            result.removeLast()
        }
        return result
    }

    private static func string<T>(from tuple: inout T, capacity: Int) -> String {
        withUnsafePointer(to: &tuple) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: capacity) {
                String(cString: $0)
            }
        }
    }
}
