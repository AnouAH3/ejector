import Testing
@testable import EjectorCore

private let fixture = """
p73746
cPython
u501
fcwd
a 
tDIR
n/Volumes/EjectTest6
ftxt
a 
tREG
n/Volumes/EjectTest6/f.txt
f3
ar
tREG
n/Volumes/EjectTest6/f.txt
p900
cQuickLookUIService
u501
f42
ar
tREG
n/Volumes/EjectTest6/.Trashes/501/photo.jpg
"""

@Test func parsesLsofRecords() {
    let holders = LsofOutputParser.parse(fixture)
    #expect(holders.count == 4)
    #expect(holders.filter { $0.pid == 73746 }.count == 3)

    let cwd = holders.first { $0.fileDescriptor == "cwd" }
    #expect(cwd?.path == "/Volumes/EjectTest6")
    #expect(cwd?.fileType == "DIR")
    #expect(cwd?.accessMode == nil)

    let readable = holders.first { $0.fileDescriptor == "3" }
    #expect(readable?.accessMode == "r")
    #expect(readable?.uid == 501)

    let quickLook = holders.first { $0.pid == 900 }
    #expect(quickLook?.command == "QuickLookUIService")
    #expect(quickLook?.path.hasSuffix(".Trashes/501/photo.jpg") == true)
}

@Test func parsesWriteAccess() {
    let output = """
    p123
    cWriter
    u501
    f5
    aw
    tREG
    n/Volumes/X/out.bin
    """
    let holders = LsofOutputParser.parse(output)
    #expect(holders.count == 1)
    #expect(holders.first?.accessMode == "w")
}

@Test func handlesEmptyOutput() {
    #expect(LsofOutputParser.parse("").isEmpty)
}

@Test func ignoresRecordWithoutName() {
    let output = """
    p123
    cWriter
    u501
    f5
    aw
    tREG
    """
    #expect(LsofOutputParser.parse(output).isEmpty)
}
