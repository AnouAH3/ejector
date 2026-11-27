import Foundation

/// A mounted volume the user can eject.
public struct MountedVolume: Identifiable, Hashable, Codable {
    public let id: String
    public let name: String
    public let mountPoint: String
    public let device: String?
    public let fileSystemType: String?
    public let totalBytes: Int64?
    public let availableBytes: Int64?
    public let isEjectable: Bool
    public let isRemovable: Bool
    public let isInternal: Bool

    public init(
        id: String,
        name: String,
        mountPoint: String,
        device: String?,
        fileSystemType: String?,
        totalBytes: Int64?,
        availableBytes: Int64?,
        isEjectable: Bool,
        isRemovable: Bool,
        isInternal: Bool
    ) {
        self.id = id
        self.name = name
        self.mountPoint = mountPoint
        self.device = device
        self.fileSystemType = fileSystemType
        self.totalBytes = totalBytes
        self.availableBytes = availableBytes
        self.isEjectable = isEjectable
        self.isRemovable = isRemovable
        self.isInternal = isInternal
    }
}

public enum VolumeDiscovery {
    /// Volumes shown in the UI: ejectable external media, never the boot volume or
    /// the synthetic `/System/Volumes/*` mounts.
    public static func ejectableVolumes(using mountState: MountStateProviding = SystemMountState()) -> [MountedVolume] {
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeIsEjectableKey,
            .volumeIsRemovableKey,
            .volumeIsInternalKey,
            .volumeIsLocalKey,
            .volumeIsBrowsableKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeLocalizedFormatDescriptionKey,
        ]
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: []
        ) ?? []

        let mounts = mountState.entries()
        var volumes: [MountedVolume] = []

        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            let mountPoint = MountTable.normalize(url.path)
            guard mountPoint != "/",
                  !mountPoint.hasPrefix("/System/"),
                  !mountPoint.hasPrefix("/Library/Developer/"),
                  !mountPoint.hasPrefix("/private/var/") else { continue }

            let isEjectable = values.volumeIsEjectable ?? false
            let isRemovable = values.volumeIsRemovable ?? false
            let isInternal = values.volumeIsInternal ?? true
            let isLocal = values.volumeIsLocal ?? true
            let isBrowsable = values.volumeIsBrowsable ?? true

            // macOS 27 上 USB 外置 SSD 的 volumeIsEjectable / volumeIsRemovable 都是 false，
            // 唯一可靠的信号是 isInternal == false；isBrowsable 用来排除系统合成卷。
            guard isLocal, isEjectable || !isInternal else { continue }
            guard isBrowsable || isEjectable else { continue }

            let entry = mounts.first { $0.mountPoint == mountPoint }
            volumes.append(
                MountedVolume(
                    id: mountPoint,
                    name: values.volumeName ?? url.lastPathComponent,
                    mountPoint: mountPoint,
                    device: entry?.device,
                    fileSystemType: entry?.fileSystemType,
                    totalBytes: values.volumeTotalCapacity.map(Int64.init),
                    availableBytes: values.volumeAvailableCapacity.map(Int64.init),
                    isEjectable: isEjectable,
                    isRemovable: isRemovable,
                    isInternal: isInternal
                )
            )
        }

        return volumes.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
