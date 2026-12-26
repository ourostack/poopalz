import OuroHXTesting
import XCTest

/// Never merges: walks from the wheel to the flush at a person's pace, for a film.
@MainActor
final class WholeWay: XCTestCase {
    private func tap(_ id: String, _ app: XCUIApplication, then seconds: Double) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 120), id)
        print("whole-way \(Date().timeIntervalSince1970) tap \(id) \(button.frame)")
        button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: seconds)
    }

    private func launch(_ extra: [String], pals: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES"] + (pals ? ["-PoopalzSeedPals", "YES"] : []) + extra
        app.launch()
        return app
    }

    /// Only opens the Duo, and leaves it open.
    func testOpen() throws {
        try OuroDuoHinge().set(.open)
        XCTAssertTrue(launch([]).buttons["wheel.drop"].firstMatch.waitForExistence(timeout: 180))
    }

    func testPals() {
        let app = launch(["-PoopalzCrowd", "4"])
        tap("wheel.drop", app, then: 2)
        tap("picker.send", app, then: 9)
        tap("celebration.done", app, then: 4)
    }

    func testBrewing() {
        let app = launch([])
        tap("wheel.brewing", app, then: 2)
        tap("picker.send", app, then: 5)
        tap("brewing.landed", app, then: 2)
        // The middle, before turning it.
        tap("meToo.drop", app, then: 2)
        app.descendants(matching: .any)["meToo"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.89)).tap()
        Thread.sleep(forTimeInterval: 2)
        tap("meToo.drop", app, then: 6)
        tap("celebration.done", app, then: 4)
    }

    func testAlone() {
        let app = launch([], pals: false)
        tap("wheel.drop", app, then: 2)
        tap("picker.send", app, then: 5)
        tap("celebration.done", app, then: 4)
    }

    func testBigText() {
        let app = launch(["-PoopalzCrowd", "8", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        app.buttons["wheel.drop"].firstMatch.tap()
        XCTAssertTrue(app.buttons["picker.send"].waitForExistence(timeout: 120))
        app.buttons["picker.send"].tap()
        Thread.sleep(forTimeInterval: 8)
        app.buttons["celebration.done"].tap()
        Thread.sleep(forTimeInterval: 4)
    }

    /// It lands on another phone of yours, and then the next one is a false alarm there.
    func testElsewhere() {
        for (what, wait) in [("lands", 8.0), ("falseAlarm", 6.0)] {
            let app = launch(["-PoopalzElsewhere", what])
            tap("wheel.brewing", app, then: 2)
            tap("picker.send", app, then: wait)
            tap("celebration.done", app, then: 4)
        }
    }
}
