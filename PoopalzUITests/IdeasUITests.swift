import XCTest

/// "Got an idea?" on Me, from writing one to taking it down. The screens' own tests are Ouro UI's; these are what Poopalz adds.
@MainActor
final class IdeasUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES",
                               "-PoopalzSeedLog", "YES", "-PoopalzTab", "me"] + extra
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
    private func send(_ idea: String, in app: XCUIApplication) {
        openTheIdeaBoard(in: app)
        let paper = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Your idea' AND elementType IN %@",
                                                                          [XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue])).firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: patience), "there's nothing to write on")
        XCTAssertTrue(says("Ideas", in: app).waitForExistence(timeout: patience), "other people's ideas didn't load")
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
        let idea = ProcessInfo.processInfo.environment["POOPALZ_IDEA"] ?? "a made up idea from our own test, a poo with a little hat"
        send(idea, in: app)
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
