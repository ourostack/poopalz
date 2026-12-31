import XCTest

/// XCTest's own waits sleep a second before they look at all, then look once a second and describe the whole screen
/// after each look that finds nothing. That was about a third of these tests' time. These wait as long and give the
/// same answer, but look at once and often. Being in this target, they're the ones its tests call.
extension XCUIElement {
    @nonobjc @discardableResult
    func waitForExistence(timeout: TimeInterval) -> Bool { waits(for: true, timeout) }

    @nonobjc @discardableResult
    func waitForNonExistence(timeout: TimeInterval) -> Bool { waits(for: false, timeout) }

    private func waits(for there: Bool, _ timeout: TimeInterval) -> Bool {
        let end = ProcessInfo.processInfo.systemUptime + timeout
        while exists != there {
            guard ProcessInfo.processInfo.systemUptime < end else { return false }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        }
        return true
    }
}
