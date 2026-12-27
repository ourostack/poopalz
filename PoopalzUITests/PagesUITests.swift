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

    /// What somebody new meets before the wheel.
    func testSaveTheFirstRun() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["OURO_FEEL_PAGES"] == "1", "pages.yml runs this once a build is out")
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES"]
        app.launch()
        let feel = OuroFeel(app), start = app.buttons["onboarding.start"]
        XCTAssertTrue(start.waitForExistence(timeout: patience), "the first run didn't open")
        feel.expect(feel.savePage("First run 1: Hello"))
        start.tap()
        let contact = app.textFields["signin.contact"].firstMatch
        XCTAssertTrue(contact.waitForExistence(timeout: patience), "there's nowhere to sign in")
        feel.expect(feel.savePage("First run 2: Sign in"))
        contact.tap()
        type("(555) 201-0123", into: contact)
        app.buttons["signin.send"].tap()
        let code = app.textFields["signin.code"].firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: patience), "no code was asked for")
        code.tap()
        code.typeText("123456")
        let name = app.textFields["profile.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: patience), "the code didn't sign in")
        feel.expect(feel.savePage("First run 3: Your name"))
        name.tap()
        type("Ari", into: name)
        // @ari is taken, so another is offered.
        let suggestion = app.buttons["profile.suggestion"], save = app.buttons["profile.save"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: patience), "no handle was offered")
        suggestion.tap()
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: save)
        waitForExpectations(timeout: patience)
        save.tap()
        XCTAssertTrue(app.buttons["duo.solo"].waitForExistence(timeout: patience), "nobody was asked to bring a pal")
        feel.expect(feel.savePage("First run 4: Bring a pal"))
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
