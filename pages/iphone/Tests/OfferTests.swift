import XCTest

/// First run's "pooping?" comes before the tabs, also after the app was closed. Only the iPhone has it.
@MainActor final class OfferTests: XCTestCase {
    private let app = XCUIApplication.fresh()
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testItIsStillThereWhenTheAppOpensAgain() {
        continueAfterFailure = false
        app.launchArguments = ["-ReadyMade", "YES"]
        app.open(URL(string: "poopalz-pages://open/pooping?firstRun=yes")!)
        see(app.staticTexts["First, turn on pings"])
        // How far they are is saved as that shows, and a button that has just come does nothing for a second.
        Thread.sleep(forTimeInterval: 2)
        app.terminate()
        app.launch()
        see(app.staticTexts["One last thing: “pooping?”"])
        XCTAssertFalse(app.buttons["Feed"].exists, "the tabs show behind it")
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "offer-\(look)"
        picture.lifetime = .keepAlways
        add(picture)
        Thread.sleep(forTimeInterval: 1.2)
        app.buttons["Not now"].tap()
        see(app.buttons["Feed"])
        see(app.staticTexts["To all 2 pals"])
    }

    private func see(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 30), "never saw \(element)")
    }
}
