import Foundation
import Testing
@testable import EjectorCore

@Test func mountTableSeesRoot() {
    #expect(MountTable.isMounted("/"))
    #expect(MountTable.normalize("/Volumes/X/") == "/Volumes/X")
    #expect(MountTable.normalize("/") == "/")
    #expect(MountTable.isMounted("/Volumes/definitely-not-a-volume-\(UUID().uuidString)") == false)
}
