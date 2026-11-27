import Testing
@testable import EjectorCore

private func holder(
    pid: Int32,
    fd: String,
    mode: String?,
    path: String,
    uid: Int32 = 501
) -> OpenFileHolder {
    OpenFileHolder(
        pid: pid,
        command: "Python",
        uid: uid,
        fileDescriptor: fd,
        accessMode: mode,
        fileType: "REG",
        path: path
    )
}

@Test func mergesDissenterAndHoldersIntoOneBlocker() {
    let dissenter = Dissenter(
        pid: 100,
        executablePath: "/usr/bin/python3",
        parentPid: 50,
        parentExecutablePath: "/bin/bash"
    )
    let holders = [
        holder(pid: 100, fd: "cwd", mode: nil, path: "/Volumes/X"),
        holder(pid: 100, fd: "3", mode: "r", path: "/Volumes/X/f.txt"),
    ]
    let snapshot = ProcessSnapshot(
        pid: 100,
        parentPid: 50,
        user: "zihanwang",
        executablePath: "/usr/bin/python3",
        arguments: "python3 script.py",
        displayName: "python3"
    )

    let blockers = BlockerBuilder.build(
        dissenter: dissenter,
        holders: holders,
        snapshots: [100: snapshot]
    )

    #expect(blockers.count == 1)
    let blocker = blockers[0]
    #expect(blocker.pid == 100)
    #expect(blocker.name == "python3")
    #expect(blocker.kind == .workingDirectory)
    #expect(blocker.parentPid == 50)
    #expect(blocker.openPaths == ["/Volumes/X", "/Volumes/X/f.txt"])
    #expect(blocker.hasWriteAccess == false)
    #expect(blocker.isRoot == false)
    #expect(blocker.reason.contains("工作目录"))
}

@Test func dissenterOnlyBecomesDiskArbitrationDissent() {
    let dissenter = Dissenter(pid: 200, executablePath: "/Applications/Backup.app/Contents/MacOS/Backup", parentPid: nil, parentExecutablePath: nil)
    let blockers = BlockerBuilder.build(dissenter: dissenter, holders: [], snapshots: [:])

    #expect(blockers.count == 1)
    #expect(blockers[0].kind == .diskArbitrationDissent)
    #expect(blockers[0].name == "Backup")
    #expect(blockers[0].reason.contains("Disk Arbitration"))
}

@Test func rootHoldersAreFlagged() {
    let holders = [holder(pid: 300, fd: "4", mode: "r", path: "/Volumes/X/a", uid: 0)]
    let blockers = BlockerBuilder.build(dissenter: nil, holders: holders, snapshots: [:])
    #expect(blockers.count == 1)
    #expect(blockers[0].isRoot)
    #expect(blockers[0].user == "root")
}

@Test func writeAccessIsSurfaced() {
    let holders = [holder(pid: 400, fd: "5", mode: "w", path: "/Volumes/X/out.bin")]
    let blockers = BlockerBuilder.build(dissenter: nil, holders: holders, snapshots: [:])
    #expect(blockers[0].hasWriteAccess)
    #expect(blockers[0].kind == .openFile)
    #expect(blockers[0].reason.contains("写入"))
}

@Test func rootBlockersSortFirst() {
    let holders = [
        holder(pid: 501, fd: "1", mode: "r", path: "/Volumes/X/u"),
        holder(pid: 502, fd: "2", mode: "r", path: "/Volumes/X/r", uid: 0),
    ]
    let blockers = BlockerBuilder.build(dissenter: nil, holders: holders, snapshots: [:])
    #expect(blockers.first?.pid == 502)
}

@Test func knownDaemonsAreRecognised() {
    #expect(BlockerBuilder.build(
        dissenter: Dissenter(pid: 1, executablePath: "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/Support/mds", parentPid: 1, parentExecutablePath: "/sbin/launchd"),
        holders: [],
        snapshots: [:]
    )[0].isKnownSystemDaemon)
}
