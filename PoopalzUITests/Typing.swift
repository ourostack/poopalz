import XCTest

extension XCTestCase {
    /// How long to wait for anything. A wait ends as soon as it's met, and GitHub's Macs can be very slow: screens that
    /// came up in the end have taken 27 seconds.
    var patience: TimeInterval { 180 }

    /// Waits until something has stayed in one place for half a second. A snapshot that can't be read counts as moving.
    func waitUntilStill(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let end = Date(timeIntervalSinceNow: patience)
        var last: CGRect?
        repeat {
            let now = MainActor.assumeIsolated { (try? element.snapshot())?.frame }
            if let now, !now.isEmpty, now == last { return }
            last = now
            usleep(500_000)
        } while Date() < end
        XCTFail("\(element) never stopped moving", file: file, line: line)
    }

    /// Types, then waits for the field to have it: on a slow runner the next tap can beat the last letters, or all of them.
    /// Two minutes, because the letters wait for iOS's keyboard process: a simulator once took 49 seconds to restart it.
    func type(_ text: String, into field: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        field.typeText(text)
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", text), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [typed], timeout: 120), .completed, "\"\(text)\" never reached the field", file: file, line: line)
    }
}
