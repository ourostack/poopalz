import XCTest

/// Takes the pictures of the app that poopalz.com and poopalz.org show, on made-up pals. site-pictures.yml runs it
/// twice, by day and by night, because it's the workflow that turns the iPhone dark. A page shows `site-wheel` as /img/app/wheel.webp and /img/app/wheel-night.webp.
///
/// The clock, the line and the poo's pose are all held, so a picture changes only when the app does. It also checks what each
/// picture's description on the sites says is in it: when that fails here, change the `alt` on the pages too.
@MainActor
final class SitePicturesUITests: XCTestCase {
    func testTakeTheSitesPictures() throws {
        try onlyForPictures()
        takeAll(night)
    }

    // The app's other pages, which stand beside the shared ones: https://github.com/ourostack/poopalz/blob/pages-side-by-side/README.md.
    // Each is named after its page's `file` in pages/pages.json, in small letters. The sites show none of them, so
    // site-pictures.yml runs these apart from the sites', and one that fails takes only its own pictures with it.

    func testOtherPagesFirstRun() throws {
        try onlyForPictures()
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES"]
        app.launch()
        take("firstrun", showing: app.buttons["onboarding.start"])
    }

    func testOtherPagesPals() throws {
        let app = try launch(at: "Pals")
        take("pallist", showing: app.buttons["pals.addButton"].firstMatch)
    }

    func testOtherPagesMe() throws {
        let app = try launch(at: "Me")
        take("me", showing: app.buttons["me.settings"])
        press("me.review", in: app)
        take("yourreview", showing: app.descendants(matching: .any)["review.share"].firstMatch)
    }

    func testOtherPagesSettings() throws {
        let app = try launch(at: "Me")
        press("me.settings", in: app)
        take("settings", showing: app.switches["me.backup"].firstMatch)
        press("settings.pooping", in: app)
        take("poopingask", showing: app.buttons["pooping.try"])
    }

    /// The end of first run, which only iOS 27 has without `-PoopalzReadyMade`.
    func testOtherPagesPoopingInFirstRun() throws {
        try onlyForPictures()
        let app = XCUIApplication()
        let asNew = ["-PoopalzFakeAPI", "YES", "-PoopalzSeedInvites", "YES", "-PoopalzPings", "on", "-PoopalzReadyMade", "YES"]
        app.launchArguments = asNew + ["-PoopalzReset", "YES"]
        app.launch()
        press("duo.solo", in: app)
        take("poopingask-firstrun", showing: app.buttons["pooping.add"])
        press("pooping.add", in: app)
        // iOS can suspend it before anything here sees it running in the background.
        let end = Date.now + patience
        while app.state == .runningForeground, Date.now < end { _ = app.wait(for: .runningBackground, timeout: 1) }
        XCTAssertNotEqual(app.state, .runningForeground, "Shortcuts didn't open")
        app.terminate()
        app.launchArguments = asNew + ["-PoopalzRanPooping", "YES"]
        app.launch()
        take("poopingask-firstrun-back", showing: app.buttons["pooping.run"])
        app.open(URL(string: "poopalz://pooping/worked")!)
        take("poopingask-firstrun-works", showing: app.buttons["pooping.done"])
    }

    func testOtherPagesIdeas() throws {
        let app = try launch(at: "Me")
        press("me.ideas", in: app)
        take("ideas", showing: app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Ideas")).firstMatch)
    }

    func testOtherPagesExport() throws {
        let app = try launch(at: "Me")
        press("Export my log", in: app)
        take("export", showing: app.buttons["Share PDF"].firstMatch)
    }

    func testOtherPagesMeToo() throws {
        let app = try launch(at: "Feed")
        press("feed.meToo", in: app)
        take("metoo", showing: app.staticTexts["Tell all your pals"])
    }

    func testOtherPagesDrawing() throws {
        let app = try launch(at: "Feed")
        press("feed.react", in: app)
        press("react.draw", in: app)
        take("drawing", showing: app.descendants(matching: .any)["draw.paper"])
    }

    private var night: String { ProcessInfo.processInfo.environment["POOPALZ_SITE_PICTURES_NIGHT"] == "1" ? "-night" : "" }

    private func onlyForPictures() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["POOPALZ_SITE_PICTURES"] == "1", "site-pictures.yml runs this")
        continueAfterFailure = false
    }

    private func launch(at tab: String) throws -> XCUIApplication {
        try onlyForPictures()
        let app = launch()
        XCTAssertTrue(app.buttons["wheel.drop"].firstMatch.waitForExistence(timeout: patience), "the wheel didn't open")
        openTab(tab, in: app)
        return app
    }

    private func take(_ name: String, showing: XCUIElement) {
        XCTAssertTrue(showing.waitForExistence(timeout: patience), "\(name) didn't open")
        take(name + night)
    }

    private func press(_ id: String, in app: XCUIApplication) {
        let button = app.descendants(matching: .any)[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: patience), "there's no \(id)")
        for _ in 0..<6 where !button.isHittable { app.swipeUp() }
        waitUntilStill(button)
        button.tap()
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES",
                               "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES",
                               "-PoopalzCrowd", "2", "-PoopalzWatching", "YES",
                               "-PoopalzLine", "0", "-PoopalzNow", "2026-12-28T12:00:00Z"]
        app.launch()
        return app
    }

    private func takeAll(_ suffix: String) {
        let app = launch()

        // "The app's wheel, with the poo waiting in the middle and a Send button that goes to all three pals"
        let send = app.buttons["wheel.drop"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: patience), "the wheel didn't open")
        waitUntilStill(send)
        XCTAssertTrue(app.buttons["send.who"].label.hasPrefix("To all 3 pals"), app.buttons["send.who"].label)
        take("wheel\(suffix)")

        // "The Toilet, the app's feed, with drops from three pals". Before the drop, or yours would be in it.
        openTab("Feed", in: app)
        let react = app.buttons["feed.react"].firstMatch
        XCTAssertTrue(react.waitForExistence(timeout: patience), "the feed is empty")
        waitUntilStill(react)
        for pal in ["Felix", "Maya", "Theo"] {
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", pal)).firstMatch.exists, "\(pal) isn't in the feed")
        }
        take("toilet\(suffix)")

        // "Your log: a week of poos, with the shape beside two of them"
        openTab("Me", in: app)
        let log = app.descendants(matching: .any)["me.log"].firstMatch
        XCTAssertTrue(log.waitForExistence(timeout: patience), "Me has no way to the log")
        waitUntilStill(log)
        log.tap()
        let row = app.buttons["log.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: patience), "the log is empty")
        waitUntilStill(row)
        take("log\(suffix)")

        // "A poo in the private log: its shape, anything you noticed and what you had the day before"
        // An everyday one, since the newest is watery.
        let everyday = app.buttons.matching(NSPredicate(format: "identifier == 'log.row' AND label CONTAINS 'Bristol 3'")).firstMatch
        XCTAssertTrue(everyday.exists, "the log has no everyday one")
        everyday.tap()
        let shape = app.buttons["bristol.3"]
        XCTAssertTrue(shape.waitForExistence(timeout: patience), "the poo didn't open")
        waitUntilStill(shape)
        XCTAssertTrue(shape.isSelected, "the poo has no shape picked")
        take("details\(suffix)")
        app.buttons["details.done"].tap()
        XCTAssertTrue(shape.waitForNonExistence(timeout: patience), "the poo didn't close")

        // "Your loo, with a pal called Felix in there to keep you company"
        openTab("Drop", in: app)
        pressSend(in: app)
        let flush = app.buttons["celebration.done"]
        XCTAssertTrue(flush.waitForExistence(timeout: patience), "nothing was sent")
        waitUntilStill(flush)
        // He comes in a moment after you, and it says so for good once it has said how sending went.
        XCTAssertTrue(app.staticTexts["Felix is in here with you"].waitForExistence(timeout: patience), "Felix didn't come in")
        XCTAssertTrue(app.staticTexts["Popped in to keep you company 👀"].waitForExistence(timeout: patience), "it doesn't say what Felix is doing")
        take("dropped\(suffix)")
        app.terminate()
    }

    /// Two pictures the same, one after the other, so nothing is caught as it moves.
    private func take(_ name: String) {
        let end = Date(timeIntervalSinceNow: 30)
        var shot = XCUIScreen.main.screenshot(), last = Data()
        while shot.pngRepresentation != last {
            guard Date() < end else { return XCTFail("\(name) never stopped moving, so its picture would differ each time") }
            last = shot.pngRepresentation
            usleep(700_000)
            shot = XCUIScreen.main.screenshot()
        }
        let attachment = XCTAttachment(data: shot.pngRepresentation, uniformTypeIdentifier: "public.png")
        attachment.name = "site-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
