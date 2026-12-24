import XCTest

extension XCTestCase {
    /// Types, then waits for the field to have it: on a slow runner the next tap can beat the last letters, or all of them.
    func type(_ text: String, into field: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        field.typeText(text)
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", text), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [typed], timeout: 45), .completed, "\"\(text)\" never reached the field", file: file, line: line)
    }
}
