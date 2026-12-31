import XCTest

/// XCTest's own waits sleep a second before they look at all, then look once a second and describe the whole screen
/// after each look that finds nothing. That was about a third of these tests' time. These wait as long and give the
/// same answer, but look at once and often. Being in this target, they're the ones its tests call.
///
/// XCTest's lost second also let whatever had just come slide into its place, and tests measure and tap things next.
/// So once something is there, its wait goes on until it has stopped moving, for a second at most.
extension XCUIElement {
    @nonobjc @discardableResult
    func waitForExistence(timeout: TimeInterval) -> Bool {
        guard waits(for: true, timeout) else { return false }
        settle()
        return true
    }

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

    private func settle() {
        let end = ProcessInfo.processInfo.systemUptime + 1
        var last: CGRect?
        repeat {
            let now = MainActor.assumeIsolated { (try? snapshot())?.frame }
            if let now, now == last { return }
            last = now
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
        } while ProcessInfo.processInfo.systemUptime < end
    }
}
