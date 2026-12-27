import OuroFeel
import XCTest

/// Saves the app's pages, on made-up pals, for Ouro Feel's review of a build that's out (pages.yml). It judges nothing.
@MainActor
final class PagesUITests: XCTestCase {
    func testSaveThePages() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["OURO_FEEL_PAGES"] == "1", "pages.yml runs this once a build is out")
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES",
                               "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES"]
        app.launch()
        let feel = OuroFeel(app), drop = app.buttons["wheel.drop"]
        XCTAssertTrue(drop.waitForExistence(timeout: patience), "the wheel didn't open")
        feel.expect(feel.savePages())

        // What people open Poopalz to do, a page at a time, so the review can count the taps.
        app.terminate()
        app.launch()
        XCTAssertTrue(drop.waitForExistence(timeout: patience), "the wheel didn't open again")
        feel.expect(feel.savePage("Main job 1: The wheel"))
        drop.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -0.4))
            .press(forDuration: 0.1, thenDragTo: drop.coordinate(withNormalizedOffset: CGVector(dx: 1.4, dy: 0.5)))
        feel.expect(feel.savePage("Main job 2: Turned"))
        drop.tap()
        XCTAssertTrue(app.buttons["celebration.done"].waitForExistence(timeout: patience), "nothing was sent")
        feel.expect(feel.savePage("Main job 3: Sent"))
    }
}
