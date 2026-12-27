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
                               "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES",
                               // The Me page offers a review of the year at some times of it.
                               "-PoopalzNow", "2026-12-28T12:00:00Z"]
        app.launch()
        let feel = OuroFeel(app), drop = app.buttons["wheel.drop"]
        XCTAssertTrue(drop.waitForExistence(timeout: patience), "the wheel didn't open")
        rollTheSameLine(in: app)
        feel.expect(feel.savePages())

        // What people open Poopalz to do, a page at a time, so the review can count the taps.
        app.terminate()
        app.launch()
        XCTAssertTrue(drop.waitForExistence(timeout: patience), "the wheel didn't open again")
        rollTheSameLine(in: app)
        feel.expect(feel.savePage("Main job 1: The wheel"))
        // A tap on the ring, always in one place: a drag coasts on to a different kind each time.
        app.otherElements["wheel"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.11, dy: 0.5)).tap()
        feel.expect(feel.savePage("Main job 2: Turned"))
        drop.tap()
        XCTAssertTrue(app.buttons["celebration.done"].waitForExistence(timeout: patience), "nothing was sent")
        feel.expect(feel.savePage("Main job 3: Sent"))
    }

    /// What your pals get starts at one of five lines at random, and one with more words would look like a page that grew.
    private func rollTheSameLine(in app: XCUIApplication) {
        let line = app.buttons["line.text"], another = app.buttons["line.another"]
        XCTAssertTrue(line.waitForExistence(timeout: patience), "the wheel shows no line")
        var lines: [String] = []
        for _ in 0..<5 { lines.append(line.label); another.tap() }
        for _ in 0..<5 where line.label != lines.min() { another.tap() }
        XCTAssertEqual(line.label, lines.min(), "the wheel didn't come round to the same line")
    }
}
