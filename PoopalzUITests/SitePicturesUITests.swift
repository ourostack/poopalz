import XCTest

/// A probe, never merged: the private log for the two sites, on the app's made-up drops.
@MainActor
final class SitePicturesUITests: XCTestCase {
    func testPrivateLog() {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES",
                               "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES", "-PoopalzTab", "me"]
        app.launch()
        func keep(_ name: String) {
            sleep(2)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        let link = app.buttons["me.log"]
        XCTAssertTrue(link.waitForExistence(timeout: 120))
        for _ in 0..<4 where !link.isHittable { app.swipeUp() }
        link.tap()
        let row = app.descendants(matching: .any)["log.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 120))
        keep("log")
        row.tap()
        let four = app.descendants(matching: .any)["bristol.4"].firstMatch
        XCTAssertTrue(four.waitForExistence(timeout: 120))
        keep("details-opened")
        app.swipeUp()
        keep("details-up")
    }
}
