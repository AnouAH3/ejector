import Foundation

public struct UnmountAttempt {
    public let volumeName: String
    public let mountPoint: String
    public let exitCode: Int32
    public let output: String
    public let dissenter: Dissenter?
    public let isMountedAfter: Bool

    public init(
        volumeName: String,
        mountPoint: String,
        exitCode: Int32,
        output: String,
        dissenter: Dissenter?,
        isMountedAfter: Bool
    ) {
        self.volumeName = volumeName
        self.mountPoint = mountPoint
        self.exitCode = exitCode
        self.output = output
        self.dissenter = dissenter
        self.isMountedAfter = isMountedAfter
    }
}

public struct DiagnosisResult {
    public let volume: MountedVolume
    public let attempt: UnmountAttempt
    public let blockers: [Blocker]

    public init(volume: MountedVolume, attempt: UnmountAttempt, blockers: [Blocker]) {
        self.volume = volume
        self.attempt = attempt
        self.blockers = blockers
    }

    /// Truth is the mount table, not the exit code. `diskutil` can report failure
    /// while the volume is already gone (and vice versa is never observed).
    public var unmounted: Bool { !attempt.isMountedAfter }

    /// Unmounted but the caller still has things to do.
    public var blocked: Bool { !unmounted && !blockers.isEmpty }
}

public final class EjectorEngine {
    private let runner: CommandRunning
    private let mountState: MountStateProviding

    public init(
        runner: CommandRunning = ProcessCommandRunner(),
        mountState: MountStateProviding = SystemMountState()
    ) {
        self.runner = runner
        self.mountState = mountState
    }

    public func volumes() -> [MountedVolume] {
        VolumeDiscovery.ejectableVolumes(using: mountState)
    }

    public func isMounted(_ mountPoint: String) -> Bool {
        mountState.isMounted(mountPoint)
    }

    /// The primary action: try to unmount, and if it is refused, explain who refused.
    ///
    /// A failed unmount is harmless: it changes nothing on disk. That is why this is
    /// also the right way to *discover* DiskArbitration dissenters, which do not show
    /// up in `lsof` at all.
    public func diagnose(_ volume: MountedVolume) -> DiagnosisResult {
        let attempt = unmount(volume)
        guard attempt.isMountedAfter else {
            return DiagnosisResult(volume: volume, attempt: attempt, blockers: [])
        }
        let blockers = collectBlockers(for: volume, dissenter: attempt.dissenter)
        return DiagnosisResult(volume: volume, attempt: attempt, blockers: blockers)
    }

    /// Re-reads blockers without attempting an unmount.
    public func blockers(for volume: MountedVolume) -> [Blocker] {
        collectBlockers(for: volume, dissenter: nil)
    }

    public func unmount(_ volume: MountedVolume) -> UnmountAttempt {
        var output = ""
        var exitCode: Int32 = -1

        if let result = try? runner.run(
            "/usr/sbin/diskutil",
            ["unmount", volume.mountPoint],
            timeout: 45
        ) {
            output = result.combinedOutput
            exitCode = result.exitCode
        }

        return UnmountAttempt(
            volumeName: volume.name,
            mountPoint: volume.mountPoint,
            exitCode: exitCode,
            output: output,
            dissenter: DissenterParser.parse(output),
            isMountedAfter: mountState.isMounted(volume.mountPoint)
        )
    }

    public func collectBlockers(for volume: MountedVolume, dissenter: Dissenter?) -> [Blocker] {
        let holders = LsofProbe.holders(onMountPoint: volume.mountPoint, runner: runner)

        var pids = Set(holders.map(\.pid))
        if let dissenter {
            pids.insert(dissenter.pid)
        }

        var snapshots: [Int32: ProcessSnapshot] = [:]
        for pid in pids {
            if let snapshot = ProcessInspector.snapshot(pid: pid, runner: runner) {
                snapshots[pid] = snapshot
            } else if pid == dissenter?.pid, let path = dissenter?.executablePath {
                snapshots[pid] = ProcessSnapshot(
                    pid: pid,
                    parentPid: dissenter?.parentPid,
                    user: "unknown",
                    executablePath: path,
                    arguments: path,
                    displayName: ProcessInspector.displayName(for: path)
                )
            }
        }

        return BlockerBuilder.build(dissenter: dissenter, holders: holders, snapshots: snapshots)
    }
}
