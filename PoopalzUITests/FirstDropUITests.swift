import XCTest

/// First run → the wheel → a drop → private details, against the in-memory fake API.
final class FirstDropUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES"] + extra
        app.launch()
        return app
    }

    /// Saves proof screenshots when `POOPALZ_PROOF_DIR` is set (pass it as TEST_RUNNER_POOPALZ_PROOF_DIR).
    private func proof(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["POOPALZ_PROOF_DIR"] {
            let style = ProcessInfo.processInfo.environment["POOPALZ_PROOF_STYLE"] ?? "light"
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name)-\(style).png"))
        }
    }

    func testFirstRunWheelDropDetails() {
        let app = launch(["-PoopalzSeedPals", "YES"])

        let start = app.buttons["onboarding.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        proof("onboarding")
        start.tap()

        let name = app.textFields["onboarding.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Ari")
        proof("onboarding-name")
        app.buttons["onboarding.continue"].tap()

        let skip = app.buttons["onboarding.skipNotify"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        proof("onboarding-notifications")
        skip.tap()

        // The wheel.
        let wheel = app.otherElements["wheel"].firstMatch
        let drop = app.buttons["wheel.drop"]
        XCTAssertTrue(drop.waitForExistence(timeout: 10))
        if wheel.exists {
            wheel.swipeUp()
        }
        drop.tap()

        // Who to tell.
        let send = app.buttons["picker.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        proof("picker")
        send.tap()

        // The celebration.
        let details = app.buttons["celebration.details"]
        XCTAssertTrue(details.waitForExistence(timeout: 10))
        proof("celebration")
        details.tap()

        // Private details.
        let bristol = app.buttons["bristol.4"]
        XCTAssertTrue(bristol.waitForExistence(timeout: 5))
        bristol.tap()
        app.buttons["notice.pain"].tap()
        proof("details")
        app.buttons["details.save"].tap()

        // It counts on the Me tab.
        app.tabBars.buttons["Me"].tap()
        let count = app.otherElements["me.count"].firstMatch
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        XCTAssertTrue(count.label.contains("Poo Count: 1"), count.label)
    }

    func testOfflineFirstRunStillWorks() {
        let app = launch(["-PoopalzOffline", "YES"])
        app.buttons["onboarding.start"].tap()
        let name = app.textFields["onboarding.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Ari")
        app.buttons["onboarding.continue"].tap()
        app.buttons["onboarding.skipNotify"].tap()
        let drop = app.buttons["wheel.drop"]
        XCTAssertTrue(drop.waitForExistence(timeout: 10))
        drop.tap()
        app.buttons["picker.send"].tap()
        let title = app.staticTexts["celebration.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertTrue(title.label.hasPrefix("Logged"), title.label)
    }

    /// Screenshots of every main screen, for proof.
    func testMainScreens() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES"])
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: 10))
        proof("wheel")
        app.tabBars.buttons["Feed"].tap()
        let react = app.buttons["feed.react"].firstMatch
        XCTAssertTrue(react.waitForExistence(timeout: 5))
        proof("feed")
        react.tap()
        XCTAssertTrue(app.buttons["react.Fire"].waitForExistence(timeout: 3))
        proof("reaction-wheel")
        app.buttons["react.Fire"].tap()
        app.tabBars.buttons["Pals"].tap()
        XCTAssertTrue(app.buttons["pals.add"].waitForExistence(timeout: 5))
        proof("pals")
        app.tabBars.buttons["Me"].tap()
        XCTAssertTrue(app.otherElements["me.count"].firstMatch.waitForExistence(timeout: 5))
        proof("me")
        app.swipeUp()
        proof("me-scrolled")
    }

    func testEmptyStates() {
        let app = launch(["-PoopalzSkipOnboarding", "YES"])
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Feed"].tap()
        XCTAssertTrue(app.staticTexts["All quiet in here"].waitForExistence(timeout: 5))
        proof("feed-empty")
        app.tabBars.buttons["Pals"].tap()
        XCTAssertTrue(app.staticTexts["No pals yet"].waitForExistence(timeout: 5))
    }
}
