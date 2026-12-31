import OuroFeel
import OuroFeelCore
import OuroHXTesting
import XCTest

/// Poopalz on the iPhone Duo. The first tests ask a Debug build for a pose (`-PoopalzPosture`), so they run on any
/// iPhone simulator with every pull request. The last three fold a real iPhone Duo simulator through Device Hub; they
/// need Xcode 27.1 and `ouro-devicehub serve`, which the Duo tour workflow provides, and skip everywhere else.
@MainActor
final class DuoUITests: XCTestCase {
    private let seeded = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES",
                          "-PoopalzSeedLog", "YES"]

    override func setUp() {
        continueAfterFailure = true
    }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = seeded + extra
        app.launch()
        return app
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Nothing readable or tappable crosses the fold (Ouro Feel reads every element on screen).
    private func assertClearOfTheFold(_ app: XCUIApplication, spread: Bool, posture: String, file: StaticString = #filePath, line: UInt = #line) {
        let result = OuroFeel(app).clearsTheFold(spread: spread, posture: posture)
        XCTAssertTrue(result.passed, "\(posture):\n\(result.text)", file: file, line: line)
    }

    /// Open tall, the feed scrolls in the top half, so a row can be cut off at that half's lower edge: the scroll view
    /// clips it there, but the row's accessibility frame runs on under the fold, and Ouro Feel reads frames. So here
    /// Ouro Feel checks the things that never scroll (`fixed`, and the page buttons), and the feed's scroll view itself
    /// must end above the fold.
    private func assertTallClearOfTheFold(_ app: XCUIApplication, fixed: [String], posture: String, file: StaticString = #filePath, line: UInt = #line) {
        let result = OuroFeel(app).clearsTheFold(content: fixed + ["page.wheel", "page.pals", "page.me"], spread: false, posture: posture)
        XCTAssertTrue(result.passed, "\(posture):\n\(result.text)", file: file, line: line)
        let fold = element(app, "ouro.fold").frame
        let feed = app.scrollViews.containing(.staticText, identifier: "feed.name").firstMatch
        XCTAssertTrue(feed.exists, "\(posture): the feed should scroll in the top half", file: file, line: line)
        XCTAssertLessThanOrEqual(feed.frame.maxY, fold.minY + 0.5, "\(posture): the feed's scroll view runs under the fold", file: file, line: line)
    }

    /// The feed is on the top half and the page the buttons turn is on the bottom half.
    private func assertFeedAboveAndWheelBelow(_ app: XCUIApplication, posture: String, file: StaticString = #filePath, line: UInt = #line) {
        let fold = element(app, "ouro.fold")
        XCTAssertTrue(fold.waitForExistence(timeout: patience), "\(posture): the screen should split at the fold", file: file, line: line)
        let name = app.staticTexts["feed.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: patience), "\(posture): the feed should be on screen", file: file, line: line)
        let wheel = app.otherElements["wheel"].firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: patience), "\(posture): the wheel should be on screen", file: file, line: line)
        XCTAssertLessThanOrEqual(name.frame.maxY, fold.frame.minY, "\(posture): the feed belongs above the fold", file: file, line: line)
        XCTAssertGreaterThanOrEqual(wheel.frame.minY, fold.frame.maxY, "\(posture): the wheel belongs below the fold", file: file, line: line)
        // The whole wheel shows without scrolling, and it is still a circle.
        let window = app.windows.firstMatch.frame
        XCTAssertLessThanOrEqual(wheel.frame.maxY, window.maxY, "\(posture): the wheel runs off the bottom", file: file, line: line)
        XCTAssertLessThanOrEqual(wheel.frame.maxY, app.buttons["page.wheel"].frame.minY + 0.5,
                                 "\(posture): the wheel runs under the page buttons", file: file, line: line)
        XCTAssertEqual(wheel.frame.width, wheel.frame.height, accuracy: 1, "\(posture): the wheel should be square", file: file, line: line)
        // An ordinary iPhone asked for this pose has a much smaller page than a real Duo, 669 pt wide.
        let isDuo = window.width >= 600
        XCTAssertGreaterThanOrEqual(wheel.frame.width, isDuo ? 250 : 200, "\(posture): the wheel is too small to turn", file: file, line: line)
        if isDuo {
            let brewing = app.buttons["wheel.brewing"]
            XCTAssertTrue(brewing.isHittable, "\(posture): Something's brewing can't be tapped", file: file, line: line)
            XCTAssertFalse(brewing.frame.intersects(wheel.frame), "\(posture): Something's brewing is on the wheel", file: file, line: line)
            XCTAssertLessThanOrEqual(brewing.frame.maxY, app.buttons["page.wheel"].frame.minY + 0.5, "\(posture): Something's brewing runs under the page buttons", file: file, line: line)
        }
        XCTAssertTrue(app.buttons["wheel.drop"].isHittable, "\(posture): the wheel's centre can't be tapped", file: file, line: line)
        XCTAssertEqual(app.tabBars.count, 0, "\(posture): the tab bar would float on the fold", file: file, line: line)
    }

    /// Open tall and flat: the feed above the fold, the wheel below, and the page buttons turn the lower page.
    func testOpenTallSplitsAtTheFold() {
        let app = launch(["-PoopalzPosture", "tall"])
        assertFeedAboveAndWheelBelow(app, posture: "open tall")
        assertTallClearOfTheFold(app, fixed: ["wheel", "wheel.drop"], posture: "open tall")
        keep(app, "duo-tall-drop")
        let fold = element(app, "ouro.fold").frame

        XCTAssertTrue(app.buttons["page.wheel"].isSelected, "Drop should be the page you start on")
        app.buttons["page.pals"].tap()
        let add = app.buttons["pals.addButton"]
        XCTAssertTrue(add.waitForExistence(timeout: patience), "the Pals page should open")
        XCTAssertGreaterThanOrEqual(add.frame.minY, fold.maxY, "Pals belongs below the fold")
        XCTAssertTrue(app.buttons["page.pals"].isSelected)
        XCTAssertTrue(app.staticTexts["feed.name"].firstMatch.exists, "the feed stays above while the lower page turns")
        assertTallClearOfTheFold(app, fixed: ["pals.addButton"], posture: "open tall, Pals")
        keep(app, "duo-tall-pals")

        app.buttons["page.me"].tap()
        let count = element(app, "me.handle")
        XCTAssertTrue(count.waitForExistence(timeout: patience), "the Me page should open")
        XCTAssertGreaterThanOrEqual(count.frame.minY, fold.maxY, "Me belongs below the fold")
        assertTallClearOfTheFold(app, fixed: [], posture: "open tall, Me")
        keep(app, "duo-tall-me")

        app.buttons["page.wheel"].tap()
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience), "Drop should come back")
    }

    /// Open tall, you can write your own words, above the fold and clear of the keyboard. The layout is asked for here, so
    /// it can't change: the hang that came of the keyboard changing it (#366) only shows on a real or simulated Duo, in
    /// `testARealDuoThroughEveryPose`.
    func testYouCanWriteYourOwnWordsOpenTall() throws {
        for posture in ["tall", "tabletop"] {
            let app = launch(["-PoopalzPosture", posture])
            try assertYouCanWriteYourOwnWords(app, posture: posture)
            keep(app, "duo-\(posture)-own-words")
        }
    }

    /// Taps the line, types, and finds the words on the card, with the box above the fold and clear of the keyboard.
    /// `writing` runs while the box is up.
    private func assertYouCanWriteYourOwnWords(_ app: XCUIApplication, posture: String, writing: () throws -> Void = {},
                                               file: StaticString = #filePath, line: UInt = #line) throws {
        let card = app.buttons["line.text"], field = app.textFields["line.own"], keyboard = app.keyboards.firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: patience), "\(posture): the line should be on screen", file: file, line: line)
        // On an ordinary iPhone's half it's below the wheel. Dragged by the margin, as dragging the wheel turns it.
        let window = app.windows.firstMatch
        for _ in 0..<4 where !card.isHittable {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.8))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.62)))
        }
        card.tap()
        guard field.waitForExistence(timeout: patience), keyboard.waitForExistence(timeout: patience) else {
            return XCTFail("\(posture): tapping the line should bring up a box and the keyboard", file: file, line: line)
        }
        // It used to come and go without end, so once isn't enough. One look that misses it isn't either: a recording has
        // shown the box on screen all through a look that said it had gone.
        var looks = 0, missed = 0
        let end = Date(timeIntervalSinceNow: 5)
        while Date() < end || looks < 5 {
            looks += 1
            if !field.exists { missed += 1 }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.3))
        }
        XCTAssertLessThanOrEqual(missed, 1, "\(posture): the box went away by itself, in \(missed) of \(looks) looks", file: file, line: line)
        guard field.waitForExistence(timeout: 5) else {
            return XCTFail("\(posture): the box went away by itself and stayed away", file: file, line: line)
        }
        XCTAssertTrue(keyboard.exists, "\(posture): the keyboard went away by itself", file: file, line: line)
        let fold = element(app, "ouro.fold").frame
        XCTAssertFalse(fold.isEmpty, "\(posture): the screen should stay split at the fold", file: file, line: line)
        XCTAssertLessThanOrEqual(field.frame.maxY, min(fold.minY, keyboard.frame.minY), "\(posture): the box should be above the fold and the keyboard", file: file, line: line)
        XCTAssertTrue(field.isHittable, "\(posture): the box can't be tapped", file: file, line: line)
        type("Avada cadabra", into: field, file: file, line: line)
        try writing()
        app.typeText("\n")
        let kept = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Avada cadabra'"), object: card)
        XCTAssertEqual(XCTWaiter().wait(for: [kept], timeout: patience), .completed, "\(posture): the card should say your words", file: file, line: line)
        let name = app.staticTexts["feed.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: patience), "\(posture): the feed should come back", file: file, line: line)
        XCTAssertGreaterThanOrEqual(app.buttons["page.wheel"].frame.minY, element(app, "ouro.fold").frame.maxY,
                                    "\(posture): once written, the page should be back below the fold", file: file, line: line)
        // On an ordinary iPhone's half the wheel is still scrolled up from finding the line.
        if app.windows.firstMatch.frame.width >= 600 { assertFeedAboveAndWheelBelow(app, posture: "\(posture), once written", file: file, line: line) }
    }

    /// Stood on a table: the same split, and a drop sent from the lower half lands in the feed on the upper half.
    func testADropFromTheTabletopLandsInTheFeedAbove() {
        let app = launch(["-PoopalzPosture", "tabletop"])
        assertFeedAboveAndWheelBelow(app, posture: "tabletop")
        assertTallClearOfTheFold(app, fixed: ["wheel", "wheel.drop"], posture: "tabletop")
        pressSend(in: app)
        let done = app.buttons["celebration.done"]
        XCTAssertTrue(done.waitForExistence(timeout: patience), "the drop should be celebrated")
        keep(app, "duo-tabletop-celebration")
        waitUntilStill(done)
        done.tap()
        // Newest first: your drop is now the feed's top row.
        let top = app.staticTexts["feed.name"].firstMatch
        let mine = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label ==[c] 'you'"), object: top)
        XCTAssertEqual(XCTWaiter().wait(for: [mine], timeout: patience), .completed, "your drop should top the feed, which starts with \(top.label)")
        XCTAssertLessThanOrEqual(top.frame.maxY, element(app, "ouro.fold").frame.minY, "your drop belongs in the feed above the fold")
        keep(app, "duo-tabletop-after-drop")
    }

    /// However many are in the loo, everybody is in the row and nothing is pushed off the screen.
    func testACrowdFitsOnEveryScreen() {
        for (posture, many) in [("closed", 3), ("closed", 8), ("closed", 30), ("book", 3), ("tall", 30)] {
            let app = launch(["-PoopalzPosture", posture, "-PoopalzCrowd", "\(many)"])
            pressSend(in: app)
            let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'play.here' AND label BEGINSWITH 'Here: you, Felix'")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: patience), "\(posture), \(many): nobody came")
            let window = app.windows.firstMatch.frame
            XCTAssertTrue(window.contains(row.frame), "\(posture), \(many): the row is off the screen, \(row.frame)")
            keep(app, "loo-\(posture)-\(many)-arriving")
            let flush = app.buttons["celebration.done"]
            XCTAssertTrue(flush.waitForExistence(timeout: patience), "\(posture), \(many): no Flush")
            XCTAssertTrue(flush.isHittable, "\(posture), \(many): Flush can't be tapped")
            sleep(4)
            keep(app, "loo-\(posture)-\(many)")
            flush.tap()
            keep(app, "loo-\(posture)-\(many)-flushing")
            XCTAssertTrue(flush.waitForNonExistence(timeout: patience))
        }
    }

    /// Folded shut, the Duo's cover screen is an ordinary phone: the four tabs, and no fold to lay out around.
    func testFoldedShutIsThePhoneLayout() {
        let app = launch(["-PoopalzPosture", "closed"])
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.tabBars.buttons["Feed"].exists, "the cover screen keeps the tab bar")
        XCTAssertFalse(element(app, "ouro.fold").exists, "there is no fold on the cover screen")
        XCTAssertFalse(app.buttons["page.wheel"].exists)
    }

    /// The cover screen shows the newest drop under the wheel and says what is inside; tapping the drop shows the feed.
    func testTheCoverShowsTheNewestDropUnderTheWheel() {
        let app = launch(["-PoopalzPosture", "closed", "-PoopalzHold", "Lift the lid"])
        let newest = app.buttons["cover.newest"]
        XCTAssertTrue(newest.waitForExistence(timeout: patience), "the newest drop should sit under the wheel")
        XCTAssertTrue(newest.label.localizedCaseInsensitiveContains("dropped a"), "it should use the feed row's words, not \(newest.label)")
        let wheel = app.otherElements["wheel"].firstMatch
        XCTAssertGreaterThanOrEqual(newest.frame.minY, wheel.frame.maxY, "the strip belongs under the wheel")
        XCTAssertTrue(app.buttons["line.text"].isHittable, "you should see what it says before you tap")
        XCTAssertGreaterThanOrEqual(newest.frame.height, 44)
        // Your poo says it, once he has said hello. He says it for seconds, so he holds it for a slow test.
        let hint = app.staticTexts.matching(NSPredicate(format: "identifier == 'show.says' AND label BEGINSWITH 'Lift the lid'")).firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: patience), "a Duo that has never been opened should say what is inside")
        keep(app, "duo-cover-strip")
        newest.tap()
        XCTAssertTrue(app.staticTexts["feed.name"].firstMatch.waitForExistence(timeout: patience), "tapping the newest drop should show the feed")
    }

    /// At the largest text size the reaction pills under a drop grow with their emoji and every name in them,
    /// clear of each other. Held to 28 pt and side by side, their emoji were cut off.
    func testReactionPillsFitTheirEmojiAtTheLargestTextSize() {
        let app = launch(["-PoopalzTab", "feed", "-PoopalzReactions", "YES", "-PoopalzPicture", "YES", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let pills = app.descendants(matching: .any).matching(identifier: "feed.reaction")
        XCTAssertTrue(pills.firstMatch.waitForExistence(timeout: patience), "the newest seeded drop has reactions")
        XCTAssertEqual(pills.firstMatch.label, "🙌 from Felix, Bartholomew Featherstone, Maya, and Dana")
        let first = pills.element(boundBy: 0).frame
        let second = pills.element(boundBy: 1).frame
        // An emoji at this size is about 53 pt tall.
        XCTAssertGreaterThanOrEqual(first.height, 50, "a pill should be as tall as its emoji")
        XCTAssertGreaterThanOrEqual(second.height, 50, "a pill should be as tall as its emoji")
        XCTAssertFalse(first.intersects(second), "the pills overlap: \(first) and \(second)")
        XCTAssertGreaterThanOrEqual(first.minX, 0)
        XCTAssertLessThanOrEqual(max(first.maxX, second.maxX), app.frame.maxX, "a pill runs off the screen")
        // Beside the drop's emoji there's no room for "Featherstone" on one line, so the words start under it.
        let name = app.staticTexts["feed.name"].firstMatch.frame
        XCTAssertLessThan(first.minX, name.minX, "the pills should get the whole row")
        XCTAssertGreaterThanOrEqual(first.minY, name.maxY)
        keep(app, "feed-largest-text")
    }

    /// An ordinary iPhone has no cover strip: the wheel screen is as it was.
    func testAnOrdinaryIPhoneHasNoCoverStrip() {
        let app = launch(["-PoopalzHold", "Lift the lid"])
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        sleep(2)
        XCTAssertFalse(app.buttons["cover.newest"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "identifier == 'show.says' AND label BEGINSWITH 'Lift the lid'")).firstMatch.waitForExistence(timeout: 6))
    }

    /// On a phone, Me links to the whole log: a day to a heading, newest first, and it says it is private.
    func testMeLinksToTheWholeLogOnAPhone() {
        let app = launch(["-PoopalzTab", "me"])
        let link = app.buttons["me.log"]
        XCTAssertTrue(link.waitForExistence(timeout: patience), "Me should link to the log")
        XCTAssertEqual(link.label, "See all 30 drops")
        link.tap()
        XCTAssertTrue(element(app, "log.private").waitForExistence(timeout: patience), "the log should say it is private")
        // The newest seeded drop was three hours ago: today, or yesterday just after midnight.
        XCTAssertTrue(app.staticTexts["Today"].exists || app.staticTexts["Yesterday"].exists, "the newest day should be named")
        XCTAssertTrue(element(app, "log.row").exists)
        keep(app, "log-on-a-phone")
        app.buttons["bar.back"].tap()
        XCTAssertTrue(link.waitForExistence(timeout: patience), "back should return to Me")
    }

    /// The shut phone's four screens, one after another. iOS puts the clock and the tab rail down the cover's right
    /// edge there, so nothing of ours may show an edge behind them: not the top bar's end, not a row's colour. And the
    /// "+" may not sit on anything you read. All three were on Ari's phone on 2026-12-22, in a tour that passed.
    private func assertTheCoverClearsTheClockAndTabs(_ app: XCUIApplication, hinge: OuroDuoHinge) throws {
        for tab in ["Drop", "Feed", "Pals", "Me"] {
            let button = app.buttons.matching(NSPredicate(format: "label == %@", tab)).firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: patience), "the cover should show the \(tab) tab")
            button.tap()
            sleep(3)
            let feel = OuroFeel(app)
            feel.expect(feel.look())
            assertTheEdgeIsOnePlainColour(app, named: "cover, \(tab)")
            assertTheBarReachesTheTop(app, named: "cover, \(tab)")
            if tab == "Pals" { assertAddCoversNothing(app, named: "cover") }
            try hinge.shot("journey-6-cover-\(tab.lowercased())")
        }
    }

    /// Just inside the screen's trailing edge, from top to bottom, is one colour: whatever iOS draws down that side has
    /// one plain thing behind it.
    private func assertTheEdgeIsOnePlainColour(_ app: XCUIApplication, named name: String, file: StaticString = #filePath, line: UInt = #line) {
        let window = app.windows.firstMatch.frame
        // Six points in: past the clock and the tab rail, which end 20 points from the edge. The screen's corners are
        // round, so 60 points at each end are left out.
        assertOneColour(app, x: window.width - 6, from: 60, to: window.height - 60,
                        named: "\(name): something ends behind the clock or the tabs", file: file, line: line)
    }

    /// The brown bar's colour runs to the top edge of the screen, with no strip of the page above it.
    private func assertTheBarReachesTheTop(_ app: XCUIApplication, named name: String, file: StaticString = #filePath, line: UInt = #line) {
        let bar = app.navigationBars.firstMatch.frame
        XCTAssertGreaterThan(bar.height, 0, "\(name): no top bar", file: file, line: line)
        // A quarter of the way across, clear of the round corners, and down to just inside the bar, above its title.
        assertOneColour(app, x: app.windows.firstMatch.frame.width / 4, from: 1, to: bar.minY + 8,
                        named: "\(name): the page shows above the top bar", file: file, line: line)
    }

    /// The "+" sits on no text and no other button.
    private func assertAddCoversNothing(_ app: XCUIApplication, named name: String, file: StaticString = #filePath, line: UInt = #line) {
        let add = app.buttons["pals.addButton"]
        XCTAssertTrue(add.waitForExistence(timeout: patience), "\(name): Pals should have its +", file: file, line: line)
        let frame = add.frame
        let read = app.staticTexts.allElementsBoundByIndex + app.scrollViews.buttons.allElementsBoundByIndex
        // Rows scroll away under the solid top bar, so only what shows below it can be covered.
        let bar = app.navigationBars.containing(.button, identifier: "pals.addButton").firstMatch
        let shows = bar.exists ? bar.frame.maxY : 0
        let covered = read.filter {
            var part = $0.frame
            part.size.height = max(0, part.maxY - max(part.minY, shows))
            part.origin.y = max(part.minY, shows)
            let under = part.intersection(frame)
            return $0.identifier != "pals.addButton" && under.width > 1 && under.height > 1
        }
        XCTAssertTrue(covered.isEmpty, "\(name): the + at \(frame) covers \(covered.map(\.label))", file: file, line: line)
    }

    /// On every phone, the "+" on Pals covers nothing, before and after a scroll. On the iPhone Duo's cover iOS slides
    /// the whole top bar away as you scroll down, "+" and all, and brings it back when you scroll the other way.
    func testAddAPalCoversNothing() {
        let app = launch(["-PoopalzTab", "pals"])
        assertAddCoversNothing(app, named: "Pals")
        app.swipeUp()
        sleep(1)
        if !app.buttons["pals.addButton"].exists {
            keep(app, "pals-bar-away")
            // A short drag back, so the page is still scrolled when the bar returns.
            let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: 90)))
            sleep(1)
        }
        assertAddCoversNothing(app, named: "Pals, scrolled")
        keep(app, "pals-add-clear")
    }

    /// Turns the open Duo by quarters, and says whether the app followed. iOS now and then misses a turn the Duo did take,
    /// and stays as it was even in an app opened afterwards. Once more all the way round ends in the same place.
    private func turn(_ hinge: OuroDuoHinge, _ quarters: Int, toTall: Bool) throws -> Bool {
        let fold = element(XCUIApplication(), "ouro.fold")
        for quarters in [quarters, 4] {
            for _ in 0..<quarters { try hinge.rotateRight() }
            // Held tall, the fold lies across.
            let followed = expectation(for: NSPredicate { _, _ in fold.exists && (fold.frame.width > fold.frame.height) == toTall }, evaluatedWith: nil)
            if XCTWaiter().wait(for: [followed], timeout: 15) == .completed { return true }
        }
        return false
    }

    /// A real iPhone Duo held tall, in larger text: the wheel keeps its size, and "Something's brewing" is on the page
    /// beside it without scrolling. It used to drop below the bottom, with who gets it.
    func testLargeTextOnATallDuoHidesNothing() throws {
        guard ProcessInfo.processInfo.environment["OURO_DUO_POSTURE_DIR"] != nil else {
            throw XCTSkip("Needs an iPhone Duo and ouro-devicehub serve; the Duo tour workflow runs it.")
        }
        let hinge = try OuroDuoHinge()
        try hinge.set(.open)
        // Turned with no app open, the Duo can still start the next one in its old position.
        XCTAssertTrue(element(launch(), "ouro.fold").waitForExistence(timeout: patience), "open wide, the Duo should be a book")
        let isTall = try turn(hinge, 1, toTall: true)
        XCTAssertTrue(isTall, "the app didn't follow the Duo's turn, so nothing here was seen held tall")
        for size in ["XL", "XXL", "XXXL", "AccessibilityM", "AccessibilityXXXL"] {
            let app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategory\(size)", "-PoopalzLine", "0"])
            assertFeedAboveAndWheelBelow(app, posture: "open tall, text \(size)")
            // In the largest text who gets it is a scroll away, under "One brewing?".
            if size != "AccessibilityXXXL" {
                XCTAssertLessThan(app.buttons["send.who"].frame.minY + 44, app.buttons["page.wheel"].frame.minY, "open tall, text \(size): who gets it is off the page")
            }
            try hinge.shot("large-text-tall-\(size)")
            guard size == "AccessibilityM" else { continue }
            // All the way round, a kind at a time. Some say much more than others.
            let (wheel, brewing) = (app.otherElements["wheel"].firstMatch, app.buttons["wheel.brewing"])
            let top = brewing.frame.minY
            var kinds: Set<String> = []
            // A busy simulator can lose a tap or two.
            for _ in 0..<20 where kinds.count < 13 {
                let kind = wheel.value as? String
                let turned = expectation(for: NSPredicate { _, _ in wheel.value as? String != kind }, evaluatedWith: nil)
                wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.14)).tap()
                guard XCTWaiter().wait(for: [turned], timeout: 5) == .completed, let now = wheel.value as? String else { continue }
                kinds.insert(now)
                // Beside a message one line long everything sits 2 points lower, which nobody sees. It used to move 16 or more.
                XCTAssertEqual(brewing.frame.minY, top, accuracy: 4, "\(now): Something's brewing moved as the wheel turned")
            }
            XCTAssertEqual(kinds.count, 13, "that should have been every kind")
        }
        let isBook = try turn(hinge, 3, toTall: false)
        XCTAssertTrue(isBook, "the Duo should be a book again for whatever runs next")
    }

    /// Open wide, the wheel is beside The Toilet, so the one you delete there can have its details up here. Only a real fold
    /// keeps them on the wheel's page: asked for with `-PoopalzPosture`, they cover both.
    func testDetailsCloseWhenTheirPooIsDeletedBesideThem() throws {
        guard ProcessInfo.processInfo.environment["OURO_DUO_POSTURE_DIR"] != nil else {
            throw XCTSkip("Needs an iPhone Duo and ouro-devicehub serve; the Duo tour workflow runs it.")
        }
        continueAfterFailure = false
        let hinge = try OuroDuoHinge()
        try hinge.set(.open)
        let app = launch()
        XCTAssertTrue(element(app, "ouro.fold").waitForExistence(timeout: patience), "open wide, the Duo should be a book")
        pressSend(in: app)
        for button in ["celebration.done", "wheel.howWasIt"].map({ app.buttons[$0].firstMatch }) {
            XCTAssertTrue(button.waitForExistence(timeout: patience))
            waitUntilStill(button)
            button.tap()
        }
        let done = app.buttons["details.done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: patience))
        let mine = app.staticTexts.matching(identifier: "feed.name").firstMatch
        XCTAssertEqual(mine.label.lowercased(), "you")
        waitUntilStill(mine)
        showDelete(on: mine, in: app, patience: patience).tap()
        let sure = app.buttons["Delete poo"].firstMatch
        XCTAssertTrue(sure.waitForExistence(timeout: patience))
        XCTAssertFalse(done.waitForNonExistence(timeout: 2), "the details went before you answered")
        try hinge.shot("beside-details-sure")
        sure.tap()
        let gone = done.waitForNonExistence(timeout: patience)
        try hinge.shot("beside-details-gone")
        XCTAssertTrue(gone, "the details of a poo that's gone stay up")
    }

    /// A real iPhone Duo, folded by Device Hub: open wide it is a book with the wheel on the left page and the feed on
    /// the right; turned a quarter it splits top and bottom, flat and stood on a table; shut, it is the phone again
    /// and the wheel is still turned to the kind you picked.
    func testARealDuoThroughEveryPose() throws {
        guard ProcessInfo.processInfo.environment["OURO_DUO_POSTURE_DIR"] != nil else {
            throw XCTSkip("Needs an iPhone Duo and ouro-devicehub serve; the Duo tour workflow runs it.")
        }
        let hinge = try OuroDuoHinge()
        try hinge.set(.open)
        let app = launch()

        // Open wide: a book.
        let fold = element(app, "ouro.fold")
        XCTAssertTrue(fold.waitForExistence(timeout: patience), "open wide, the Duo should be a book")
        let wheel = app.otherElements["wheel"].firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: patience))
        let name = app.staticTexts["feed.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: patience))
        XCTAssertGreaterThan(fold.frame.height, fold.frame.width, "open wide, the fold stands upright: \(fold.frame)")
        XCTAssertLessThanOrEqual(wheel.frame.maxX, fold.frame.minX, "the wheel belongs on the left page")
        XCTAssertGreaterThanOrEqual(name.frame.minX, fold.frame.maxX, "the feed belongs on the right page")
        XCTAssertLessThanOrEqual(wheel.frame.maxY, app.windows.firstMatch.frame.maxY, "the whole wheel shows without scrolling")
        XCTAssertEqual(app.tabBars.count, 0, "the tab bar would float on the fold")
        assertClearOfTheFold(app, spread: true, posture: "open wide (book)")
        assertTheEdgeIsOnePlainColour(app, named: "open wide (book)")
        try hinge.shot("journey-1-book")

        // Tap a kind on the rim, so there is a pick to keep. (A swipe across the wheel starts on its centre, which is
        // the send button.)
        let before = try XCTUnwrap(wheel.value as? String)
        // The rim uses a zero-distance drag inside a scroll view. Keep one finger still through touch delivery.
        wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.11, dy: 0.5)).press(forDuration: 0.2)
        let turned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != nil AND value != %@", before), object: wheel)
        XCTAssertEqual(XCTWaiter().wait(for: [turned], timeout: patience), .completed, "the wheel should register the rim tap before folding")
        let picked = wheel.value as? String ?? ""
        XCTAssertFalse(picked.isEmpty, "the wheel should say which kind it is turned to")
        XCTAssertNotEqual(picked, before, "tapping a kind on the rim should turn the wheel to it")
        XCTAssertFalse(app.buttons["celebration.done"].exists, "picking a kind should not send a drop")

        // The page buttons turn the left page; the feed stays on the right.
        app.buttons["page.pals"].tap()
        let add = app.buttons["pals.addButton"]
        XCTAssertTrue(add.waitForExistence(timeout: patience))
        XCTAssertLessThanOrEqual(add.frame.maxX, fold.frame.minX, "Pals belongs on the left page")
        assertClearOfTheFold(app, spread: true, posture: "open wide (book), Pals")
        try hinge.shot("journey-2-book-pals")

        // Me is a spread of its own: your log on the left page, your counts and Gut Report on the right, no feed.
        app.buttons["page.me"].tap()
        let privateLine = element(app, "log.private")
        XCTAssertTrue(privateLine.waitForExistence(timeout: patience), "the log should be Me's left page")
        XCTAssertLessThanOrEqual(privateLine.frame.maxX, fold.frame.minX, "the log belongs on the left page")
        let row = element(app, "log.row")
        XCTAssertTrue(row.exists, "the seeded log should list its drops")
        XCTAssertLessThanOrEqual(row.frame.maxX, fold.frame.minX, "a log row belongs on the left page")
        let handle = element(app, "me.handle")
        XCTAssertTrue(handle.waitForExistence(timeout: patience))
        XCTAssertGreaterThanOrEqual(handle.frame.minX, fold.frame.maxX, "Me belongs on the right page")
        XCTAssertFalse(app.staticTexts["feed.name"].firstMatch.exists, "the private log should not sit beside the feed")
        XCTAssertFalse(app.buttons["me.log"].exists, "beside the log, Me needs no link to it")
        assertClearOfTheFold(app, spread: true, posture: "open wide (book), Me")
        try hinge.shot("journey-2-book-me")
        app.buttons["page.wheel"].tap()

        // The book held half open is still a book.
        try hinge.set(.partiallyOpen)
        XCTAssertTrue(fold.waitForExistence(timeout: patience), "half open, the book should stay a book")
        waitUntilStill(wheel)
        XCTAssertLessThanOrEqual(wheel.frame.maxX, fold.frame.minX, "half open: the wheel belongs on the left page")
        assertClearOfTheFold(app, spread: true, posture: "book held half open")
        try hinge.shot("journey-3-book-half-open")

        // Turned a quarter and bent: stood on a table.
        try hinge.set(.open)
        try hinge.rotateRight()
        try hinge.set(.partiallyOpen)
        assertFeedAboveAndWheelBelow(app, posture: "tabletop")
        assertTallClearOfTheFold(app, fixed: ["wheel", "wheel.drop"], posture: "tabletop")
        XCTAssertEqual(wheel.value as? String, picked, "the wheel should keep your pick through a turn")
        try hinge.shot("journey-4-tabletop")

        // Flat again, still tall.
        try hinge.set(.open)
        assertFeedAboveAndWheelBelow(app, posture: "open tall")
        assertTallClearOfTheFold(app, fixed: ["wheel", "wheel.drop"], posture: "open tall")
        try hinge.shot("journey-5-tall")
        try assertYouCanWriteYourOwnWords(app, posture: "open tall") { try hinge.shot("journey-5-tall-writing") }

        // Shut: the cover screen is the phone, with your pick kept.
        try hinge.set(.closed)
        // On the Duo's cover the tabs are a floating pill, which is not always a tab bar to the test: look for the Feed
        // tab by its name, and say what was on screen if it is missing.
        let feedTab = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Feed")).firstMatch
        if !feedTab.waitForExistence(timeout: patience) { print("DUO-EVIDENCE cover without tabs\n\(app.debugDescription)") }
        XCTAssertTrue(feedTab.exists, "shut, the cover screen should show the tabs")
        XCTAssertFalse(fold.exists, "there is no fold on the cover screen")
        XCTAssertTrue(wheel.waitForExistence(timeout: patience))
        XCTAssertEqual(wheel.value as? String, picked, "the wheel should keep your pick when the Duo shuts")
        let newest = app.buttons["cover.newest"]
        XCTAssertTrue(newest.waitForExistence(timeout: patience), "shut, the newest drop should sit under the wheel")
        XCTAssertGreaterThanOrEqual(newest.frame.minY, wheel.frame.maxY, "the strip belongs under the wheel")
        XCTAssertLessThanOrEqual(newest.frame.maxY, app.windows.firstMatch.frame.maxY, "the strip should show without scrolling")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "identifier == 'show.says' AND label BEGINSWITH 'Lift the lid'")).firstMatch.exists, "a Duo that has been opened needs no hint about what is inside")
        try hinge.shot("journey-6-cover")
        try assertTheCoverClearsTheClockAndTabs(app, hinge: hinge)

        // Leave the simulator open wide and upright for whatever runs next.
        try hinge.set(.open)
        try hinge.rotateRight()
        try hinge.rotateRight()
        try hinge.rotateRight()

        // In a book the pals rest on one page, never across the fold.
        // The cover check above ended on Me, so turn back to the wheel.
        let drop = app.buttons.matching(NSPredicate(format: "label == %@", "Drop")).firstMatch
        XCTAssertTrue(drop.waitForExistence(timeout: patience), "open as a book, the page buttons should show Drop")
        drop.tap()
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience), "open as a book, the wheel should have its drop button")
        app.buttons["send.who"].tap()
        let pal = app.buttons["picker.pal"].firstMatch
        XCTAssertTrue(pal.waitForExistence(timeout: 15), "in a book, the pals should open")
        try hinge.shot("journey-7-book-picker")
        func assertOnOnePage() {
            XCTAssertTrue(pal.frame.maxX <= fold.frame.minX + 0.5 || pal.frame.minX >= fold.frame.maxX - 0.5,
                          "in a book, the pals should rest on one page, not across the fold (\(pal.frame), fold \(fold.frame))")
        }
        assertOnOnePage()
        // VoiceOver reads Close beside the title, then the choices.
        let read = try identifiers(app).filter { ["picker.close", "picker.all"].contains($0) }
        XCTAssertEqual(read, ["picker.close", "picker.all"], "in a book, VoiceOver should read the pals top to bottom, with one Close")

        // Shut and opened again with the pals up, they're still up, on one page, with the same pal picked.
        pal.tap()
        XCTAssertTrue(pal.isSelected, "tapping a pal should pick them")
        try hinge.set(.closed)
        XCTAssertTrue(pal.waitForExistence(timeout: patience), "shutting the Duo should keep the pals open")
        XCTAssertTrue(pal.isSelected, "shutting the Duo should keep the pal you picked")
        try hinge.shot("journey-8-cover-picker")
        var pickers: [Int] = []
        try hinge.set(.open) { pickers.append(app.buttons.matching(identifier: "picker.all").count) }
        XCTAssertLessThanOrEqual(pickers.max() ?? 0, 1, "opening the Duo should never show the pals twice (\(pickers))")
        XCTAssertTrue(fold.waitForExistence(timeout: patience))
        XCTAssertTrue(pal.waitForExistence(timeout: patience), "opening the Duo should keep the pals open")
        XCTAssertTrue(pal.isSelected, "opening the Duo should keep the pal you picked")
        assertOnOnePage()
        try hinge.shot("journey-9-book-picker-kept")

        // Closed, the wheel says who, and nothing has been sent until its middle is tapped.
        let close = app.buttons["picker.close"].firstMatch
        XCTAssertTrue(close.isHittable, "in a book, the pals should have a Close button in reach")
        close.tap()
        XCTAssertTrue(pal.waitForNonExistence(timeout: 15), "in a book, Close should shut the pals")
        XCTAssertTrue(app.buttons["send.who"].label.hasPrefix("To Felix"), app.buttons["send.who"].label)
        let flush = app.buttons["celebration.done"]
        XCTAssertFalse(flush.waitForExistence(timeout: 3), "picking pals should send nothing")
        pressSend(in: app)
        XCTAssertTrue(flush.waitForExistence(timeout: 15), "in a book, one tap should send it")
        try hinge.shot("journey-10-book-sent")

        // What you were typing is kept too.
        app.buttons["page.pals"].tap()
        app.buttons["pals.addButton"].tap()
        let code = app.textFields["pals.code"]
        XCTAssertTrue(code.waitForExistence(timeout: 15), "the + on Pals should open Add a pal")
        code.tap()
        type("maya", into: code)
        try hinge.set(.closed)
        XCTAssertTrue(code.waitForExistence(timeout: patience), "shutting the Duo should keep Add a pal open")
        XCTAssertEqual(code.value as? String, "maya", "shutting the Duo should keep what you typed")
        try hinge.set(.open)
        XCTAssertTrue(fold.waitForExistence(timeout: patience))
        XCTAssertTrue(code.waitForExistence(timeout: patience), "opening the Duo should keep Add a pal open")
        XCTAssertEqual(code.value as? String, "maya", "opening the Duo should keep what you typed")
        XCTAssertLessThanOrEqual(code.frame.maxX, fold.frame.minX + 0.5, "Add a pal should rest on Pals' page (\(code.frame), fold \(fold.frame))")
        try hinge.shot("journey-10-book-add-kept")
        app.buttons["pals.addClose"].tap()
        XCTAssertTrue(code.waitForNonExistence(timeout: 15), "Close should shut Add a pal")

        // Edit profile rests on the right page, and the page buttons on the left still take taps. Turning the page
        // closes it, and it is still closed when you come back. By position: the open sheet hides them from the test.
        let toDrop = app.buttons["page.wheel"], toMe = app.buttons["page.me"]
        XCTAssertTrue(toMe.waitForExistence(timeout: 15))
        toMe.tap()
        let edit = app.buttons["me.edit"], profileName = app.textFields["profile.name"]
        XCTAssertTrue(edit.waitForExistence(timeout: 15), "Me should have Edit profile")
        // On the open Duo an application-relative tap went to display 0 while Drop was on display 3.
        XCTAssertTrue(toDrop.waitForExistence(timeout: 15))
        let window = app.windows.firstMatch
        let bounds = window.frame
        let frame = toDrop.frame
        XCTAssertTrue(bounds.contains(frame), "Drop \(frame) should be inside the open window \(bounds)")
        let dropPoint = window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX - bounds.minX, dy: frame.midY - bounds.minY))
        edit.tap()
        XCTAssertTrue(profileName.waitForExistence(timeout: 15), "Edit profile should open")
        XCTAssertEqual(window.frame, bounds)
        dropPoint.tap()
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: 15), "with a sheet on the right page, the left page should still turn")
        XCTAssertTrue(profileName.waitForNonExistence(timeout: 15), "turning the page should close Edit profile")
        toMe.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 15))
        XCTAssertFalse(profileName.waitForExistence(timeout: 3), "Edit profile should stay closed when you come back to Me")
        try hinge.shot("journey-11-book-me-again")

        // Settings is a page on Me's, and shutting the phone keeps your place in it.
        app.buttons["me.settings"].tap()
        let telemetry = app.switches["me.telemetry"].firstMatch
        XCTAssertTrue(telemetry.waitForExistence(timeout: 15), "Settings should open")
        try hinge.shot("journey-12-book-settings")
        app.buttons["bar.back"].tap()
        XCTAssertTrue(telemetry.waitForNonExistence(timeout: 15), "in a book, Back should leave Settings")
        app.buttons["me.settings"].tap()
        XCTAssertTrue(telemetry.waitForExistence(timeout: 15), "Settings should open again")
        try hinge.set(.closed)
        XCTAssertTrue(telemetry.waitForExistence(timeout: patience), "shutting the Duo should keep Settings open")
        try hinge.shot("journey-13-cover-settings")
    }

    /// Every identifier on screen, in the order VoiceOver reads.
    private func identifiers(_ app: XCUIApplication) throws -> [String] {
        func walk(_ e: XCUIElementSnapshot) -> [String] { [e.identifier] + e.children.flatMap(walk) }
        return walk(try app.snapshot())
    }
}
