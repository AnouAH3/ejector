import Testing
@testable import EjectorCore

@Test func parsesRealDissentOutput() {
    let output = """
    Volume EjectTest4 on disk15s1 failed to unmount: dissented by PID 73316 (/Library/Developer/CommandLineTools/Library/Frameworks/Python3.framework/Versions/3.9/Resources/Python.app/Contents/MacOS/Python)
    Dissenter parent PPID 73297 (/bin/bash)
    """

    let dissenter = DissenterParser.parse(output)
    #expect(dissenter?.pid == 73316)
    #expect(dissenter?.executablePath?.hasSuffix("MacOS/Python") == true)
    #expect(dissenter?.parentPid == 73297)
    #expect(dissenter?.parentExecutablePath == "/bin/bash")
}

@Test func parsesDissenterWithoutParent() {
    let output = "Volume X failed to unmount: dissented by PID 42 (/usr/bin/open)"
    let dissenter = DissenterParser.parse(output)
    #expect(dissenter?.pid == 42)
    #expect(dissenter?.executablePath == "/usr/bin/open")
    #expect(dissenter?.parentPid == nil)
}

@Test func ignoresOutputWithoutDissenter() {
    #expect(DissenterParser.parse("Volume X on disk1s1 unmounted") == nil)
    #expect(DissenterParser.parse("Unmount failed for /Volumes/X") == nil)
    #expect(DissenterParser.parse("") == nil)
}

@Test func parsesDissentLineWithSpacesInPath() {
    let output = "failed to unmount: dissented by PID 7 (/Applications/My App.app/Contents/MacOS/My App)"
    let dissenter = DissenterParser.parse(output)
    #expect(dissenter?.pid == 7)
    #expect(dissenter?.executablePath == "/Applications/My App.app/Contents/MacOS/My App")
}
