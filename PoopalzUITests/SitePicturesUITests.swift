import XCTest

/// Takes the pictures of the app that poopalz.com and poopalz.org show, on made-up pals. site-pictures.yml runs it
/// twice, by day and by night, because it's the workflow that turns the iPhone dark. A page shows `site-wheel` as /img/app/wheel.webp and /img/app/wheel-night.webp.
///
/// The clock, the line and the poo's pose are all held, so a picture changes only when the app does. It also checks what each
/// picture's description on the sites says is in it: when that fails here, change the `alt` on the pages too.
@MainActor
final class SitePicturesUITests: XCTestCase {
    func testTakeTheSitesPictures() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["POOPALZ_SITE_PICTURES"] == "1", "site-pictures.yml runs this")
        continueAfterFailure = false
        takeAll(ProcessInfo.processInfo.environment["POOPALZ_SITE_PICTURES_NIGHT"] == "1" ? "-night" : "")
    }

    /// The app's other pages, which stand beside the shared ones: https://github.com/ourostack/poopalz/blob/pages-side-by-side/README.md.
    /// Each is named after its page's `file` in pages/pages.json, in small letters. The sites show none of them.
    func testTakeTheOtherPages() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["POOPALZ_SITE_PICTURES"] == "1", "site-pictures.yml runs this")
        continueAfterFailure = false
        let suffix = ProcessInfo.processInfo.environment["POOPALZ_SITE_PICTURES_NIGHT"] == "1" ? "-night" : ""
        func take(_ name: String, showing: XCUIElement) {
            XCTAssertTrue(showing.waitForExistence(timeout: patience), "\(name) didn't open")
            self.take(name + suffix)
        }

        let new = XCUIApplication()
        new.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES"]
        new.launch()
        take("firstrun", showing: new.buttons["onboarding.start"])
        new.terminate()

        let app = launch()
        func waitForTheWheel() {
            XCTAssertTrue(app.buttons["wheel.drop"].firstMatch.waitForExistence(timeout: patience), "the wheel didn't open")
        }
        waitForTheWheel()
        open("Pals", in: app)
        take("pallist", showing: app.buttons["pals.addButton"].firstMatch)

        open("Me", in: app)
        take("me", showing: app.buttons["me.settings"])
        press("me.review", in: app)
        take("yourreview", showing: app.descendants(matching: .any)["review.share"].firstMatch)
        press("review.close", in: app)
        press("me.settings", in: app)
        take("settings", showing: app.switches["me.backup"].firstMatch)
        press("settings.pooping", in: app)
        take("poopingask", showing: app.buttons["pooping.try"])
        app.terminate()

        app.launch()
        waitForTheWheel()
        open("Me", in: app)
        press("me.ideas", in: app)
        take("ideas", showing: app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Ideas")).firstMatch)
        app.terminate()

        app.launch()
        waitForTheWheel()
        open("Me", in: app)
        press("Export my log", in: app)
        take("export", showing: app.buttons["Share PDF"].firstMatch)
        app.terminate()

        app.launch()
        waitForTheWheel()
        open("Feed", in: app)
        press("feed.meToo", in: app)
        take("metoo", showing: app.staticTexts["Tell all your pals"])
        app.terminate()

        app.launch()
        waitForTheWheel()
        open("Feed", in: app)
        press("feed.react", in: app)
        press("react.draw", in: app)
        take("drawing", showing: app.descendants(matching: .any)["draw.paper"])
        app.terminate()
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
        open("Feed", in: app)
        let react = app.buttons["feed.react"].firstMatch
        XCTAssertTrue(react.waitForExistence(timeout: patience), "the feed is empty")
        waitUntilStill(react)
        for pal in ["Felix", "Maya", "Theo"] {
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", pal)).firstMatch.exists, "\(pal) isn't in the feed")
        }
        take("toilet\(suffix)")

        // "Your log: a week of poos, with the shape beside two of them"
        open("Me", in: app)
        let log = app.descendants(matching: .any)["me.log"].firstMatch
        XCTAssertTrue(log.waitForExistence(timeout: patience), "Me has no way to the log")
        waitUntilStill(log)
        log.tap()
        let row = app.buttons["log.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: patience), "the log is empty")
        waitUntilStill(row)
        take("log\(suffix)")

        // "A poo in the private log: its shape, anything you noticed and what you had the day before"
        row.tap()
        let shape = app.buttons["bristol.7"]
        XCTAssertTrue(shape.waitForExistence(timeout: patience), "the poo didn't open")
        waitUntilStill(shape)
        XCTAssertTrue(shape.isSelected, "the poo has no shape picked")
        take("details\(suffix)")
        app.buttons["details.done"].tap()
        XCTAssertTrue(shape.waitForNonExistence(timeout: patience), "the poo didn't close")

        // "The app saying Dropped! and that three pals have been told"
        open("Drop", in: app)
        pressSend(in: app)
        let flush = app.buttons["celebration.done"]
        XCTAssertTrue(flush.waitForExistence(timeout: patience), "nothing was sent")
        waitUntilStill(flush)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "3 pals")).firstMatch.exists, "it doesn't say three pals were told")
        take("dropped\(suffix)")
        app.terminate()
    }

    private func open(_ name: String, in app: XCUIApplication) {
        let tab = app.tabBars.buttons[name]
        tab.tap()
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: tab)
        XCTAssertEqual(XCTWaiter().wait(for: [selected], timeout: patience), .completed, "the \(name) tab didn't open")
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
