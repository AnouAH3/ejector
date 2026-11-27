import Foundation
import Testing
@testable import EjectorCore

private func repairVolume() -> MountedVolume {
    MountedVolume(
        id: "/Volumes/Repair",
        name: "Repair",
        mountPoint: "/Volumes/Repair",
        device: "/dev/disk9s1",
        fileSystemType: "apfs",
        totalBytes: nil,
        availableBytes: nil,
        isEjectable: true,
        isRemovable: false,
        isInternal: false
    )
}

private func blocker(pid: Int32 = 100, isRoot: Bool = false) -> Blocker {
    Blocker(
        pid: pid,
        name: "python3",
        user: isRoot ? "root" : "tester",
        executablePath: "/usr/bin/python3",
        parentPid: nil,
        kind: .openFile,
        openPaths: ["/Volumes/Repair/file.txt"],
        hasWriteAccess: false,
        isRoot: isRoot
    )
}

private func result(mounted: Bool, blockers: [Blocker]) -> DiagnosisResult {
    DiagnosisResult(
        volume: repairVolume(),
        attempt: UnmountAttempt(
            volumeName: "Repair",
            mountPoint: "/Volumes/Repair",
            exitCode: mounted ? 1 : 0,
            output: "",
            dissenter: nil,
            isMountedAfter: mounted
        ),
        blockers: blockers
    )
}

private final class ScriptedDiagnoser: DiagnosisProviding {
    private let results: [DiagnosisResult]
    private(set) var calls = 0

    init(_ results: [DiagnosisResult]) {
        self.results = results
    }

    func diagnose(_ volume: MountedVolume) -> DiagnosisResult {
        defer { calls += 1 }
        return results[min(calls, results.count - 1)]
    }
}

private final class ProcessSet {
    var alive: Set<Int32>
    var termCalls = 0
    var killCalls = 0
    var rootCalls = 0

    init(_ alive: Set<Int32>) {
        self.alive = alive
    }

    func terminate(_ pids: [Int32], force: Bool) -> [TerminationOutcome] {
        if force { killCalls += 1 } else { termCalls += 1 }
        return pids.map { TerminationOutcome(pid: $0, error: nil) }
    }

    func terminateAsRoot(_ pids: [Int32], force: Bool) -> [TerminationOutcome] {
        rootCalls += 1
        alive.subtract(pids)
        return pids.map { TerminationOutcome(pid: $0, error: nil) }
    }

    func waitForExit(_ pids: [Int32], timeout: TimeInterval) -> [Int32] {
        pids.filter { alive.contains($0) }
    }

    func isAlive(_ pid: Int32) -> Bool {
        alive.contains(pid)
    }
}

@Test func ejectsImmediatelyWhenNothingHoldsTheVolume() {
    let diagnoser = ScriptedDiagnoser([result(mounted: false, blockers: [])])
    let processes = ProcessSet([])

    let outcome = Repairer.repair(
        volume: repairVolume(),
        diagnosing: diagnoser,
        terminate: processes.terminate,
        terminateAsRoot: processes.terminateAsRoot,
        waitForExit: processes.waitForExit,
        isAlive: processes.isAlive
    )

    #expect(outcome == .ejected(rounds: 1))
    #expect(processes.termCalls == 0)
    #expect(diagnoser.calls == 1)
}

@Test func quitsBlockersAndRetriesUntilEjected() {
    let diagnoser = ScriptedDiagnoser([
        result(mounted: true, blockers: [blocker(pid: 100)]),
        result(mounted: false, blockers: []),
    ])
    let processes = ProcessSet([100])

    let outcome = Repairer.repair(
        volume: repairVolume(),
        diagnosing: diagnoser,
        terminate: { pids, force in
            if !force { processes.alive.subtract(pids) }
            return processes.terminate(pids, force: force)
        },
        terminateAsRoot: processes.terminateAsRoot,
        waitForExit: processes.waitForExit,
        isAlive: processes.isAlive
    )

    #expect(outcome == .ejected(rounds: 2))
    #expect(processes.termCalls == 1)
    #expect(processes.killCalls == 0)
}

@Test func escalatesToSIGKILLWhenTermIsIgnored() {
    let diagnoser = ScriptedDiagnoser([
        result(mounted: true, blockers: [blocker(pid: 200)]),
        result(mounted: false, blockers: []),
    ])
    let processes = ProcessSet([200])

    let outcome = Repairer.repair(
        volume: repairVolume(),
        diagnosing: diagnoser,
        terminate: { pids, force in
            if force { processes.alive.subtract(pids) }
            return processes.terminate(pids, force: force)
        },
        terminateAsRoot: processes.terminateAsRoot,
        waitForExit: processes.waitForExit,
        isAlive: processes.isAlive
    )

    #expect(outcome == .ejected(rounds: 2))
    #expect(processes.termCalls == 1)
    #expect(processes.killCalls == 1)
    #expect(processes.rootCalls == 0)
}

@Test func usesOnePrivilegedPromptForSurvivingRootProcesses() {
    let diagnoser = ScriptedDiagnoser([
        result(mounted: true, blockers: [blocker(pid: 300, isRoot: true)]),
        result(mounted: false, blockers: []),
    ])
    let processes = ProcessSet([300])

    let outcome = Repairer.repair(
        volume: repairVolume(),
        diagnosing: diagnoser,
        terminate: processes.terminate,
        terminateAsRoot: processes.terminateAsRoot,
        waitForExit: processes.waitForExit,
        isAlive: processes.isAlive
    )

    #expect(outcome == .ejected(rounds: 2))
    #expect(processes.termCalls == 1)
    #expect(processes.killCalls == 1)
    #expect(processes.rootCalls == 1)
}

@Test func reportsWhenNothingVisibleBlocksTheVolume() {
    let diagnoser = ScriptedDiagnoser([result(mounted: true, blockers: [])])
    let processes = ProcessSet([])

    let outcome = Repairer.repair(
        volume: repairVolume(),
        diagnosing: diagnoser,
        terminate: processes.terminate,
        terminateAsRoot: processes.terminateAsRoot,
        waitForExit: processes.waitForExit,
        isAlive: processes.isAlive
    )

    #expect(outcome == .noVisibleBlockers(rounds: 1))
    #expect(processes.termCalls == 0)
}

@Test func givesUpAfterMaxRounds() {
    let diagnoser = ScriptedDiagnoser([result(mounted: true, blockers: [blocker(pid: 400)])])
    let processes = ProcessSet([400])

    let outcome = Repairer.repair(
        volume: repairVolume(),
        diagnosing: diagnoser,
        maxRounds: 2,
        terminate: processes.terminate,
        // This process ignores every signal, including the privileged one.
        terminateAsRoot: { pids, _ in pids.map { TerminationOutcome(pid: $0, error: nil) } },
        waitForExit: processes.waitForExit,
        isAlive: processes.isAlive
    )

    #expect(outcome == .blocked(rounds: 2, remainingPids: [400]))
    #expect(processes.termCalls == 2)
    #expect(diagnoser.calls == 2)
}

@Test func reportsEveryRound() {
    let diagnoser = ScriptedDiagnoser([
        result(mounted: true, blockers: [blocker(pid: 500)]),
        result(mounted: false, blockers: []),
    ])
    let processes = ProcessSet([500])
    var rounds: [Int] = []

    _ = Repairer.repair(
        volume: repairVolume(),
        diagnosing: diagnoser,
        terminate: { pids, force in
            if !force { processes.alive.subtract(pids) }
            return processes.terminate(pids, force: force)
        },
        terminateAsRoot: processes.terminateAsRoot,
        waitForExit: processes.waitForExit,
        isAlive: processes.isAlive,
        onRound: { round, _ in rounds.append(round) }
    )

    #expect(rounds == [1, 2])
}
