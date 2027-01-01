import Foundation
import Testing

@Suite struct KeptOnThePhoneTests {
    /// Whoever moves the iPhone to the shared pages works from that list, so a setting that isn't in it would be lost.
    @Test func everySettingIsInTheList() throws {
        let root = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        let list = try String(contentsOf: root.appendingPathComponent("pages/on-the-phone.md"), encoding: .utf8)
        let listed = Set(list.matches(of: /`(poopalz\.[A-Za-z0-9]+)/).map { String($0.1) })
        var found: Set<String> = []
        for folder in ["Poopalz", "PoopalzWidgets", "Packages/PoopalzCore/Sources"] {
            let files = try #require(FileManager.default.enumerator(at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil))
            for case let file as URL in files where file.pathExtension == "swift" {
                found.formUnion(try String(contentsOf: file, encoding: .utf8).matches(of: /"(poopalz\.[A-Za-z0-9]+)/).map { String($0.1) })
            }
        }
        // Our site, the stand-in server's own settings, and what a locked log is sealed with.
        let others: Set = ["poopalz.com", "poopalz.fake", "poopalz.log"]
        #expect(found.contains("poopalz.account"))
        #expect(found.subtracting(listed).subtracting(others) == [])
    }
}
