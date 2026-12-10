import Foundation
import ScreenPinMacPlatform
import Testing

@Test func instanceLockExcludesAnotherOpenAndIsReleasedWithItsOwner() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(
        "snaprill-test-\(UUID()).lock"
    )
    defer { do { try FileManager.default.removeItem(at: file) } catch { Issue.record(error) } }
    var first = try ApplicationInstanceLock(url: file)
    #expect(first != nil)
    #expect(try ApplicationInstanceLock(url: file) == nil)
    first = nil
    #expect(try ApplicationInstanceLock(url: file) != nil)
}
