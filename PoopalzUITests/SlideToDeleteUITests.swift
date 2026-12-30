import XCTest

/// Deleting one of your own from its row, in your log and in The Toilet. CI runs these on iOS 26, where you press and hold,
/// and feel-duo.yml runs them on iOS 27, where the row slides.
final class SlideToDeleteUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func launch(_ tab: String, _ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", tab] + extra
        app.launch()
        return app
    }

    @MainActor private func proof(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        (shot.name, shot.lifetime) = (name, .keepAlways)
        add(shot)
    }

    /// Asks, says no, asks again and says yes.
    @MainActor private func delete(_ row: XCUIElement, in app: XCUIApplication, saying words: String, not others: String? = nil, _ name: String) {
        let sure = app.buttons["Delete poo"].firstMatch
        let before = row.label
        var delete = showDelete(on: row, in: app, patience: patience)
        proof(app, "\(name)-shown")
        delete.tap()
        XCTAssertTrue(sure.waitForExistence(timeout: patience))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.exists, "the question doesn't say \(words)")
        if let others { XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", others)).firstMatch.exists, "the question says \(others)") }
        proof(app, "\(name)-sure")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(sure.waitForNonExistence(timeout: patience))
        XCTAssertEqual(row.label, before, "Cancel changed something")
        delete = showDelete(on: row, in: app, patience: patience)
        delete.tap()
        XCTAssertTrue(sure.waitForExistence(timeout: patience))
        sure.tap()
        XCTAssertTrue(sure.waitForNonExistence(timeout: patience))
    }

    @MainActor func testFromYourLog() {
        let app = launch("me", ["-PoopalzSeedLog", "YES"])
        let rows = app.buttons.matching(identifier: "log.row")
        let link = app.descendants(matching: .any)["me.log"].firstMatch
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN {'me.log', 'log.row'}")).firstMatch.waitForExistence(timeout: patience))
        // An open iPhone Duo has the log beside Me, with nothing to go back from.
        let pushed = !rows.firstMatch.exists
        if pushed { link.tap() }
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: patience))
        waitUntilStill(rows.firstMatch)
        let next = rows.element(boundBy: 1).label
        XCTAssertNotEqual(rows.firstMatch.label, next)
        delete(rows.firstMatch, in: app, saying: "from your log", "log-delete")
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", next), object: rows.firstMatch)
        XCTAssertEqual(XCTWaiter().wait(for: [moved], timeout: patience), .completed, "it's still in the log")
        proof(app, "log-delete-gone")

        // A slide all the way asks too.
        if rowsSlide {
            slide(rows.firstMatch, allTheWay: true)
            let sure = app.buttons["Delete poo"].firstMatch
            XCTAssertTrue(sure.waitForExistence(timeout: patience), "a slide all the way doesn't ask")
            app.buttons["Cancel"].firstMatch.tap()
            XCTAssertTrue(sure.waitForNonExistence(timeout: patience))
            XCTAssertEqual(rows.firstMatch.label, next, "it went before you answered")
        }
        // The row still opens, the list still scrolls, and a swipe from the edge still goes back.
        rows.firstMatch.tap()
        XCTAssertTrue(app.buttons["details.done"].waitForExistence(timeout: patience))
        app.buttons["details.done"].tap()
        XCTAssertTrue(app.buttons["details.done"].waitForNonExistence(timeout: patience))
        let top = rows.firstMatch.frame.minY
        app.swipeUp()
        XCTAssertTrue(!rows.firstMatch.exists || rows.firstMatch.frame.minY < top - 50 || rows.firstMatch.label != next, "the log doesn't scroll")
        guard pushed else { return }
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.6))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.6)), withVelocity: 200, thenHoldForDuration: 0)
        XCTAssertTrue(rows.firstMatch.waitForNonExistence(timeout: patience), "a swipe from the edge doesn't go back")
    }

    /// The one here has reactions and isn't in the log.
    @MainActor func testFromTheToilet() {
        let app = launch("feed", ["-PoopalzReactions", "YES"])
        let fire = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'feed.reaction' AND label == '🔥 from Theo'")).firstMatch
        XCTAssertTrue(fire.waitForExistence(timeout: patience))
        let names = app.staticTexts.matching(identifier: "feed.name")
        XCTAssertEqual(names.firstMatch.label.lowercased(), "you")

        // A pal's isn't yours to delete.
        let theirs = names.element(boundBy: 1)
        if rowsSlide { slide(theirs) } else { theirs.press(forDuration: 1.2) }
        XCTAssertFalse(app.buttons["Delete"].waitForExistence(timeout: 3), "a pal's row has Delete")
        // Where theirs has a menu, this shuts it.
        if app.buttons["Report"].exists { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.04)).tap() }
        XCTAssertTrue(app.buttons["Report"].waitForNonExistence(timeout: patience))

        delete(names.firstMatch, in: app, saying: "The Toilet and your pals' feeds", not: "your log", "toilet-delete")
        XCTAssertTrue(fire.waitForNonExistence(timeout: patience), "it's still in The Toilet")
        XCTAssertNotEqual(names.firstMatch.label.lowercased(), "you")
        proof(app, "toilet-delete-gone")

        // Pulling for more doesn't bring it back, and pals' can still be reacted to.
        let top = names.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        top.press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 400)))
        XCTAssertFalse(fire.waitForExistence(timeout: 3))
        let react = app.buttons["feed.react"].firstMatch
        waitUntilStill(react)
        react.tap()
        let joy = app.buttons["react.Tears of joy"]
        XCTAssertTrue(joy.waitForExistence(timeout: patience))
        waitUntilStill(joy)
        joy.tap()
        XCTAssertTrue(joy.waitForNonExistence(timeout: patience))
    }

    /// Open, a Duo has the wheel beside The Toilet, so the one you delete there can have its details up here.
    @MainActor func testItsDetailsCloseWithIt() {
        let app = launch("wheel", ["-PoopalzPosture", "book"])
        pressSend(in: app)
        XCTAssertTrue(app.buttons["celebration.done"].waitForExistence(timeout: patience))
        waitUntilStill(app.buttons["celebration.done"])
        app.buttons["celebration.done"].tap()
        XCTAssertTrue(app.buttons["wheel.howWasIt"].waitForExistence(timeout: patience))
        waitUntilStill(app.buttons["wheel.howWasIt"])
        app.buttons["wheel.howWasIt"].tap()
        let done = app.buttons["details.done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: patience))
        let mine = app.staticTexts.matching(identifier: "feed.name").firstMatch
        XCTAssertEqual(mine.label.lowercased(), "you")
        waitUntilStill(mine)
        showDelete(on: mine, in: app, patience: patience).tap()
        let sure = app.buttons["Delete poo"].firstMatch
        XCTAssertTrue(sure.waitForExistence(timeout: patience))
        proof(app, "beside-details-sure")
        sure.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: patience), "the details of a poo that's gone stay up")
        proof(app, "beside-details-gone")
    }
}
