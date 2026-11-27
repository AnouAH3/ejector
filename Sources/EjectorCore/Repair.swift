import Foundation

/// Source of diagnosis results for the repair loop. `EjectorEngine` is the real one;
/// tests can supply a scripted implementation.
public protocol DiagnosisProviding {
    func diagnose(_ volume: MountedVolume) -> DiagnosisResult
}

extension EjectorEngine: DiagnosisProviding {}

public enum RepairOutcome: Equatable {
    /// The volume is no longer mounted: safe to unplug.
    case ejected(rounds: Int)
    /// Something is still alive after the last round.
    case blocked(rounds: Int, remainingPids: [Int32])
    /// Nothing visible is holding the volume, yet the system refuses to unmount it.
    case noVisibleBlockers(rounds: Int)

    public var succeeded: Bool {
        if case .ejected = self { return true }
        return false
    }
}

/// Drives the "一键修复" flow: diagnose → quit the blockers → wait → diagnose again,
/// until the volume is gone or we run out of rounds.
///
/// Each round starts with a fresh `diskutil unmount` (inside `diagnose`). That matters
/// because DiskArbitration reports only one dissenter at a time, so the loop is the
/// only way to peel several holders off one after another.
public enum Repairer {
    public typealias Terminate = (_ pids: [Int32], _ force: Bool) -> [TerminationOutcome]
    public typealias Wait = (_ pids: [Int32], _ timeout: TimeInterval) -> [Int32]
    public typealias Alive = (_ pid: Int32) -> Bool
    public typealias RoundHandler = (_ round: Int, _ result: DiagnosisResult) -> Void

    public static func repair(
        volume: MountedVolume,
        diagnosing: DiagnosisProviding,
        maxRounds: Int = 6,
        gracePeriod: TimeInterval = 1.5,
        terminate: Terminate = { ProcessTerminator.terminate($0, force: $1) },
        terminateAsRoot: Terminate = { ProcessTerminator.terminateAsRoot($0, force: $1) },
        waitForExit: Wait = { ProcessTerminator.waitForExit($0, timeout: $1) },
        isAlive: Alive = { ProcessInspector.isAlive($0) },
        onRound: RoundHandler = { _, _ in }
    ) -> RepairOutcome {
        precondition(maxRounds > 0, "maxRounds must be greater than 0")

        var lastPids: [Int32] = []

        for round in 1...maxRounds {
            let result = diagnosing.diagnose(volume)
            onRound(round, result)

            if result.unmounted { return .ejected(rounds: round) }
            if result.blockers.isEmpty { return .noVisibleBlockers(rounds: round) }

            let pids = result.blockers.map(\.pid)
            lastPids = pids

            _ = terminate(pids, false)
            var survivors = waitForExit(pids, gracePeriod).filter(isAlive)

            if !survivors.isEmpty {
                _ = terminate(survivors, true)
                survivors = survivors.filter(isAlive)
            }

            if !survivors.isEmpty {
                _ = terminateAsRoot(survivors, true)
            }
        }

        return .blocked(rounds: maxRounds, remainingPids: lastPids.filter(isAlive))
    }
}
