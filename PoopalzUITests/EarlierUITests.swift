import XCTest

/// Adding one you forgot, and changing when one was, from your log.
final class EarlierUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func launch(_ tab: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES", "-PoopalzTab", tab]
        app.launch()
        return app
    }

    @MainActor private func proof(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        (shot.name, shot.lifetime) = (name, .keepAlways)
        add(shot)
    }

    @MainActor private func tap(_ button: XCUIElement) {
        XCTAssertTrue(button.waitForExistence(timeout: patience), "\(button) isn't there")
        waitUntilStill(button)
        button.tap()
    }

    /// An open iPhone Duo has the log beside Me, with nothing to go in to.
    @MainActor private func openLog(_ app: XCUIApplication) -> XCUIElement {
        let add = app.buttons["log.addEarlier"].firstMatch
        if !add.waitForExistence(timeout: 5) { tap(app.buttons["me.log"].firstMatch) }
        XCTAssertTrue(add.waitForExistence(timeout: patience))
        proof(app, "earlier-log")
        return add
    }

    @MainActor private func waitFor(_ format: String, _ words: String, on element: XCUIElement, _ problem: String) {
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: format, words), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [done], timeout: patience), .completed, "\(problem): \(element.exists ? element.label : "gone")")
    }

    /// The seeded log has one from three hours ago on top, then one a day. The sheet starts an hour ago, so just after midnight
    /// both are yesterday. Two days ago is under the top one at any hour (#541).
    @MainActor func testAddOneFromEarlier() {
        let app = launch("me")
        tap(openLog(app))
        let middle = app.buttons["earlier.drop"].firstMatch
        XCTAssertTrue(middle.waitForExistence(timeout: patience))
        waitUntilStill(middle)
        proof(app, "earlier-sheet")

        // Nothing is added until you've said which it was.
        XCTAssertEqual(middle.label, "Pick one")
        app.descendants(matching: .any)["earlier"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.41, dy: 0.88)).tap()
        waitFor("label == %@", "Add it, with #beer", on: middle, "the wheel didn't turn")
        let day = Calendar.current.date(byAdding: .day, value: -2, to: .now)!
            .formatted(.dateTime.weekday(.wide).month(.abbreviated).day().locale(Locale(identifier: "en_US")))
        pick(daysAgo: 2, in: app.datePickers["earlier.when"].firstMatch, of: app, patience: patience, "earlier-calendar")
        let pals = app.switches["earlier.pals"].firstMatch
        XCTAssertTrue(pals.exists)
        XCTAssertTrue(app.staticTexts["It goes in The Toilet. Nobody gets a ping."].exists)
        proof(app, "earlier-picked")
        tap(middle)
        XCTAssertTrue(middle.waitForNonExistence(timeout: patience), "the sheet stayed up")
        XCTAssertTrue(app.staticTexts["Added to \(day)"].waitForExistence(timeout: patience))
        proof(app, "earlier-added")
        // The newest is still on top, and this one is under it.
        let rows = app.buttons.matching(identifier: "log.row")
        XCTAssertFalse(rows.firstMatch.label.contains("Beer"), rows.firstMatch.label)
        XCTAssertTrue(rows.matching(NSPredicate(format: "label CONTAINS[c] 'beer' AND label CONTAINS 'Sent to pals'")).firstMatch.waitForExistence(timeout: patience))
    }

    @MainActor func testChangeWhenOneWas() {
        let app = launch("me")
        _ = openLog(app)
        let rows = app.buttons.matching(identifier: "log.row")
        let next = rows.element(boundBy: 1).label
        tap(rows.firstMatch)
        let when = app.datePickers["details.when"].firstMatch
        XCTAssertTrue(when.waitForExistence(timeout: patience))
        waitUntilStill(when)
        proof(app, "when-before")
        pick(daysAgo: 3, in: when, of: app, patience: patience, "when-calendar")
        tap(app.buttons["details.done"].firstMatch)
        XCTAssertTrue(when.waitForNonExistence(timeout: patience))
        // It has moved down, so the one under it is first.
        waitFor("label == %@", next, on: rows.firstMatch, "it's still on top")
        proof(app, "when-after")
    }
}
