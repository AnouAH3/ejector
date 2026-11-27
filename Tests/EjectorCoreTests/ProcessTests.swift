import Darwin
import Foundation
import Testing
@testable import EjectorCore

@Test func runsEcho() throws {
    let result = try ProcessCommandRunner().run("/bin/echo", ["hello"], timeout: 5)
    #expect(result.succeeded)
    #expect(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "hello")
}

@Test func capturesNonZeroExitAndStderr() throws {
    let result = try ProcessCommandRunner().run("/bin/sh", ["-c", "echo oops >&2; exit 3"], timeout: 5)
    #expect(result.exitCode == 3)
    #expect(result.stderr.contains("oops"))
}

@Test func timesOutSlowCommands() {
    #expect(throws: CommandError.self) {
        _ = try ProcessCommandRunner().run("/bin/sleep", ["3"], timeout: 0.3)
    }
}

@Test func processInspectorSeesItself() {
    let pid = getpid()
    #expect(ProcessInspector.isAlive(pid))
    let snapshot = ProcessInspector.snapshot(pid: pid)
    #expect(snapshot?.pid == pid)
    #expect(snapshot?.user == NSUserName())
    #expect(!(snapshot?.displayName.isEmpty ?? true))
    #expect(ProcessInspector.executablePath(pid: pid) != nil)
}

@Test func deadProcessIsNotAlive() {
    #expect(ProcessInspector.isAlive(999_999) == false)
    #expect(ProcessTerminator.waitForExit([999_999], timeout: 1).isEmpty)
}

@Test func termMissingProcessReportsNotFound() {
    let outcomes = ProcessTerminator.terminate([999_999], force: false)
    #expect(outcomes.count == 1)
    #expect(outcomes[0].error == .notFound)
}
