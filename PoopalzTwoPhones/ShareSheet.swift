import XCTest

extension XCTestCase {
    /// Taps Copy on the share sheet, until the sheet goes. PoopalzUITests uses this file too.
    /// iOS lists Copy before its sheet can take a tap, and drops one that comes too soon.
    @MainActor func copyFromTheShareSheet(_ app: XCUIApplication, patience: TimeInterval, file: StaticString = #filePath, line: UInt = #line) {
        let copy = app.descendants(matching: .any)["Copy"].firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: patience), "the share sheet has no Copy", file: file, line: line)
        let end = Date.now + patience
        repeat {
            if copy.isHittable { copy.tap() }
            if copy.waitForNonExistence(timeout: 5) { return }
        } while Date.now < end
        XCTFail("Copy never took a tap", file: file, line: line)
    }
}
