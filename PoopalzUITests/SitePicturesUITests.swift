import XCTest

/// Takes the pictures of the app that poopalz.com and poopalz.org show, by day and by night, on made-up pals
/// (.github/workflows/site-pictures.yml). A page shows `site-wheel` as /img/app/wheel.webp and /img/app/wheel-night.webp.
///
/// The clock, the line and the poo's pose are all held, so a picture changes only when the app does. It also checks what each
/// picture's description on the sites says is in it: when that fails here, change the `alt` on the pages too.
@MainActor
final class SitePicturesUITests: XCTestCase {
    func testTakeTheSitesPictures() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["POOPALZ_SITE_PICTURES"] == "1", "site-pictures.yml runs this")
        continueAfterFailure = false
        let before = XCUIDevice.shared.appearance
        defer { XCUIDevice.shared.appearance = before }
        for (appearance, suffix) in [(XCUIDevice.Appearance.light, ""), (.dark, "-night")] {
            XCUIDevice.shared.appearance = appearance
            takeAll(suffix)
        }
    }

    private func takeAll(_ suffix: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES",
                               "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES",
                               "-PoopalzLine", "0", "-PoopalzNow", "2026-12-28T12:00:00Z"]
        app.launch()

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
        let shape = app.buttons["bristol.6"]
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
