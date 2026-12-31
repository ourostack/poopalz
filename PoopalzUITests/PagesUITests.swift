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
                               // What your pals get is one of five lines at random, and a longer one would look like a page that grew.
                               "-PoopalzLine", "0",
                               // The Me page offers a review of the year at some times of it.
                               "-PoopalzNow", "2026-12-28T12:00:00Z"]
        app.launch()
        let feel = OuroFeel(app), drop = app.buttons["wheel.drop"]
        XCTAssertTrue(drop.waitForExistence(timeout: patience), "the wheel didn't open")
        feel.expect(feel.savePages())

        // What people open Poopalz to do, a page at a time, so the review can count the taps.
        app.terminate()
        app.launch()
        XCTAssertTrue(drop.waitForExistence(timeout: patience), "the wheel didn't open again")
        feel.expect(feel.savePage("Main job 1: The wheel"))
        // A tap on the ring, always in one place: a drag coasts on to a different kind each time.
        app.otherElements["wheel"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.11, dy: 0.5)).tap()
        feel.expect(feel.savePage("Main job 2: Turned"))
        drop.tap()
        XCTAssertTrue(app.buttons["celebration.done"].waitForExistence(timeout: patience), "nothing was sent")
        feel.expect(feel.savePage("Main job 3: Sent"))
    }

    /// The pages people meet with no pals yet, while an answer is on its way, with notifications off and with no signal: an
    /// app's stray words often sit there.
    func testSaveTheInBetweenPages() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["OURO_FEEL_PAGES"] == "1", "pages.yml runs this once a build is out")
        continueAfterFailure = true
        let new = ["-PoopalzReset", "YES"], pals = ["-PoopalzSeedPals", "YES"]
        for (tab, name) in [("wheel", "Drop"), ("feed", "Feed"), ("pals", "Pals"), ("me", "Me")] {
            saveBetween("No pals yet: \(name)", tab, name, new)
        }
        for (tab, name, answer) in [("wheel", "Drop", nil), ("feed", "Feed", "feed.react"), ("pals", "Pals", "pals.more")] {
            saveBetween("Waiting for an answer: \(name)", tab, name, new + pals + ["-PoopalzHoldAnswers", "YES"], before: answer)
        }
        saveBetween("Notifications off: Me", "me", "Me", new + pals + ["-PoopalzPings", "off"], says: "Pings are off")
        // Signed in with pals first, because losing signal comes later. Opened again without the reset, it's all still there.
        let app = openBetween("pals", new + pals)
        XCTAssertTrue(saying("Felix", in: app).waitForExistence(timeout: patience), "the pals never came")
        app.terminate()
        // Each says something it says only with no signal, or only to somebody signed in.
        for (tab, name, says) in [("wheel", "Drop", "Offline: drops still go"), ("feed", "Feed", "You're offline"), ("pals", "Pals", "Felix"), ("me", "Me", "poopalz_ari")] {
            saveBetween("No signal: \(name)", tab, name, pals + ["-PoopalzOffline", "YES"], says: says)
        }
    }

    private func openBetween(_ tab: String, _ more: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzLine", "0",
                               "-PoopalzNow", "2026-12-28T12:00:00Z", "-PoopalzTab", tab] + more
        app.launch()
        return app
    }

    private func saying(_ words: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    /// Saves a page once its tab is open and it says `says`, and only while the answer `before` isn't there, so no page is
    /// saved under a name it isn't.
    private func saveBetween(_ page: String, _ tab: String, _ name: String, _ more: [String], says: String? = nil, before answer: String? = nil) {
        let app = openBetween(tab, more)
        defer { app.terminate() }
        let isOpen = expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: app.tabBars.buttons[name])
        guard XCTWaiter.wait(for: [isOpen], timeout: patience) == .completed else { return XCTFail("\(page): the tab never opened, so it was not saved") }
        if let says, !saying(says, in: app).waitForExistence(timeout: patience) { return XCTFail("\(page): it never said \"\(says)\", so it was not saved") }
        let feel = OuroFeel(app)
        feel.expect(feel.savePage(page))
        if let answer { XCTAssertFalse(app.descendants(matching: .any)[answer].firstMatch.exists, "\(page): the answer came, so it isn't that page") }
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
}
