import XCTest

/// "Got an idea?" on Me, from writing one to taking it down. The screens' own tests are Ouro UI's; these are what Poopalz adds.
@MainActor
final class IdeasUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String] = [], tab: String = "me") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES",
                               "-PoopalzSeedLog", "YES", "-PoopalzTab", tab] + extra
        app.launch()
        return app
    }

    private func proof(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        (shot.name, shot.lifetime) = (name, .keepAlways)
        add(shot)
    }

    private func says(_ words: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    /// Scrolls to it, and taps once it's still.
    private func tap(_ button: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(button.waitForExistence(timeout: patience), "no \(button)")
        for _ in 0..<5 where !button.isHittable { app.swipeUp() }
        waitUntilStill(button)
        button.tap()
    }

    /// Writes an idea and sends it. Returns once it's pinned up.
    private func send(_ idea: String, in app: XCUIApplication, besideOthers: Bool = true) {
        openTheIdeaBoard(in: app)
        let paper = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Your idea' AND elementType IN %@",
                                                                          [XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue])).firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: patience), "there's nothing to write on")
        if besideOthers { XCTAssertTrue(says("Ideas", in: app).waitForExistence(timeout: patience), "other people's ideas didn't load") }
        proof(app, "ideas-1-board")
        paper.tap()
        type(idea, into: paper)
        let line = says("Everyone can see your idea, without your name.", in: app)
        XCTAssertTrue(line.waitForExistence(timeout: patience), "it doesn't say who sees it")
        XCTAssertTrue(line.label.contains("Cloudflare's AI reads it first."), "it doesn't say whose AI reads it: \(line.label)")
        proof(app, "ideas-2-written")
        tap(app.buttons["Send"].firstMatch, in: app)
        XCTAssertTrue(app.staticTexts["Yours"].waitForExistence(timeout: patience), "it isn't under Yours")
        XCTAssertTrue(says(idea, in: app).exists)
        proof(app, "ideas-3-sent")
    }

    func testAnIdeaFromStartToFinish() {
        let app = launch(), idea = "a poo with a little hat"
        send(idea, in: app)
        // Its answer comes while you're elsewhere. Me says so, and nothing opens by itself.
        app.buttons["bar.back"].tap()
        app.buttons["Feed"].firstMatch.tap()
        app.buttons["Me"].firstMatch.tap()
        XCTAssertTrue(says("There's an answer", in: app).waitForExistence(timeout: patience), "Me doesn't say there's an answer")
        XCTAssertFalse(app.buttons["Yes, that!"].exists, "it opened by itself")
        proof(app, "ideas-4-news-on-me")
        openTheIdeaBoard(in: app)
        XCTAssertTrue(app.buttons["Yes, that!"].waitForExistence(timeout: patience))
        proof(app, "ideas-5-is-this-what-you-meant")
        tap(app.buttons["Yes, that!"], in: app)
        XCTAssertTrue(says("We'll tell you when it's in the app.", in: app).waitForExistence(timeout: patience))
        proof(app, "ideas-6-yes")
        tap(app.buttons["Take it down"].firstMatch, in: app)
        XCTAssertTrue(app.staticTexts["Yours"].waitForNonExistence(timeout: patience), "it's still there")
        proof(app, "ideas-7-taken-down")
    }

    /// Me says yours is in. A tap goes to it, with your words under it until you leave. It starts on the wheel, as opening the
    /// app does, because a wheel that's already there behind Me is told less when you come back to it.
    func testYoursOpensWhereItIs() {
        let app = launch(["-PoopalzIdeaIsIn", "yours"], tab: "wheel")
        let wheel = app.buttons["wheel.drop"].firstMatch, caption = app.descendants(matching: .any)["idea.caption"].firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: patience))
        app.buttons["Me"].firstMatch.tap()
        XCTAssertTrue(says("It's in: a poo with a little hat", in: app).waitForExistence(timeout: patience), "Me doesn't say it's in")
        XCTAssertFalse(wheel.isHittable, "it opened by itself")
        openTheIdeaBoard(in: app)
        XCTAssertTrue(caption.waitForExistence(timeout: patience), "nothing at the wheel says it was your idea")
        XCTAssertEqual(caption.label, "Your idea: a poo with a little hat")
        XCTAssertTrue(wheel.isHittable && caption.isHittable, "it's off the screen")
        sleep(3)
        XCTAssertTrue(caption.exists, "it went while you were looking at it")
        proof(app, "ideas-in-1-yours-at-the-wheel")
        app.buttons["Me"].firstMatch.tap()
        XCTAssertTrue(app.buttons["me.ideas"].firstMatch.waitForExistence(timeout: patience))
        XCTAssertFalse(says("It's in:", in: app).exists, "it's still news")
        sleep(3)
        app.buttons["Drop"].firstMatch.tap()
        _ = sendInItsPlace(in: app)
        XCTAssertFalse(caption.exists, "it's still framed the next time")
        // The board still has the way there.
        app.buttons["Me"].firstMatch.tap()
        openTheIdeaBoard(in: app)
        tap(app.buttons["Show me"].firstMatch, in: app)
        XCTAssertTrue(caption.waitForExistence(timeout: patience), "Show me didn't go there")
    }

    /// Somebody else's gets one line under the thing, once.
    func testSomebodyElsesIsNewOnce() {
        let app = launch(["-PoopalzIdeaIsIn", "new"], tab: "wheel")
        let line = app.staticTexts["New: his little hat"].firstMatch
        XCTAssertTrue(app.buttons["wheel.drop"].firstMatch.waitForExistence(timeout: patience))
        app.buttons["Me"].firstMatch.tap()
        // Once the page has it, so does the board.
        openTheIdeaBoard(in: app)
        XCTAssertTrue(says("a poo with a little hat", in: app).waitForExistence(timeout: patience))
        app.buttons["Drop"].firstMatch.tap()
        XCTAssertTrue(line.waitForExistence(timeout: patience), "the wheel doesn't say what's new")
        proof(app, "ideas-in-2-new-at-the-wheel")
        app.buttons["Me"].firstMatch.tap()
        XCTAssertTrue(app.buttons["me.ideas"].firstMatch.waitForExistence(timeout: patience))
        app.buttons["Drop"].firstMatch.tap()
        _ = sendInItsPlace(in: app)
        XCTAssertFalse(line.exists, "it says so again")
    }

    /// With no signal the page says so, and has a way to try again.
    func testWithNoSignal() {
        let app = launch(["-PoopalzIdeasOffline", "YES"])
        openTheIdeaBoard(in: app)
        XCTAssertTrue(app.buttons["Try again"].waitForExistence(timeout: patience), "it doesn't say it didn't load")
        proof(app, "ideas-no-signal")
    }

    /// The same against the real service, on the board for made-up ideas or the one a build uses. It writes to a live service,
    /// so it runs only when somebody asks for it: `TEST_RUNNER_POOPALZ_IDEAS_BOARD=rehearsal`.
    func testOnTheLiveService() throws {
        let board = ProcessInfo.processInfo.environment["POOPALZ_IDEAS_BOARD"] ?? ""
        try XCTSkipIf(board.isEmpty, "it writes to the live service")
        // Whatever goes wrong, it goes on to take the idea down, so nobody meets a test on the board.
        continueAfterFailure = true
        let app = launch(["-PoopalzIdeasBoard", board])
        let idea = ProcessInfo.processInfo.environment["POOPALZ_IDEA"] ?? "a poo wearing a tiny party hat"
        // A live board can be empty, and then it has no "Ideas" heading.
        send(idea, in: app, besideOthers: false)
        // An answer takes minutes. The page looks again each time it opens.
        let waiting = says("You'll usually get an answer in a few minutes.", in: app), end = Date(timeIntervalSinceNow: 40 * 60)
        var isAnswered = false
        while !isAnswered, Date() < end {
            app.buttons["bar.back"].tap()
            sleep(30)
            openTheIdeaBoard(in: app)
            sleep(5)
            isAnswered = !waiting.exists && !says("No answer yet.", in: app).exists && says(idea, in: app).exists
        }
        proof(app, "live-ideas-answer")
        XCTAssertTrue(isAnswered, "no answer in 40 minutes")
        let down = app.buttons["Take it down"].firstMatch
        for back in ["See the other ideas", "Not now"] where !down.exists && app.buttons[back].exists { app.buttons[back].tap() }
        tap(down, in: app)
        XCTAssertTrue(app.staticTexts["Yours"].waitForNonExistence(timeout: patience), "it wasn't taken down")
        proof(app, "live-ideas-taken-down")
    }
}
