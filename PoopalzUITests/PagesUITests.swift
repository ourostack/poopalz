import OuroFeel
import XCTest

/// Saves the app's pages, on made-up pals, for Ouro Feel's review of a build that goes out. It judges nothing.
@MainActor
final class PagesUITests: XCTestCase {
    func testSaveThePages() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["OURO_FEEL_PAGES"] == "1", "Saves pages for the build that goes out")
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES",
                               "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES"]
        app.launch()
        let feel = OuroFeel(app), wheel = app.buttons["wheel.drop"]
        XCTAssertTrue(wheel.waitForExistence(timeout: patience), "the wheel didn't open")
        feel.expect(feel.savePages())

        app.terminate()
        app.launch()
        XCTAssertTrue(wheel.waitForExistence(timeout: patience), "the wheel didn't open again")
        feel.expect(feel.savePage("Main job 1: The wheel"))
        wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -0.4))
            .press(forDuration: 0.1, thenDragTo: wheel.coordinate(withNormalizedOffset: CGVector(dx: 1.4, dy: 0.5)))
        feel.expect(feel.savePage("Main job 2: Turned"))
        wheel.tap()
        XCTAssertTrue(app.buttons["picker.send"].waitForExistence(timeout: patience), "the picker didn't open")
        feel.expect(feel.savePage("Main job 3: Who to tell"))
        app.buttons["picker.send"].tap()
        XCTAssertTrue(app.buttons["celebration.done"].waitForExistence(timeout: patience), "nothing was sent")
        feel.expect(feel.savePage("Main job 4: Sent"))
    }
}
