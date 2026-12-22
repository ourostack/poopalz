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

    /// Opens a tab and waits until it's selected. A test of one tab's screen launches on it instead (`-PoopalzTab`).
    private func openTab(_ name: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let tab = app.tabBars.buttons[name]
        tab.tap()
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: tab)
        XCTAssertEqual(XCTWaiter().wait(for: [selected], timeout: 30), .completed, "the \(name) tab didn't open", file: file, line: line)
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

    /// Several screenshots back to back, to catch an animation part-way.
    private func frames(_ name: String, count: Int = 3) {
        for index in 1...count { proof("\(name)-\(index)") }
    }

    /// A fast flick up the right-hand side of the wheel, so it turns on with momentum before it snaps to a kind.
    private func flick(_ app: XCUIApplication) {
        let wheel = app.otherElements["wheel"].firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5))
        let start = wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.72))
        let end = wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.22))
        start.press(forDuration: 0.02, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
    }

    /// The wheel and its centre share one middle, so the ring turns about the teal disc's centre.
    private func assertWheelCentred(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let wheel = app.otherElements["wheel"].firstMatch.frame
        let drop = app.buttons["wheel.drop"].frame
        XCTAssertEqual(wheel.midX, drop.midX, accuracy: 1, "wheel \(wheel) vs centre \(drop)", file: file, line: line)
        XCTAssertEqual(wheel.midY, drop.midY, accuracy: 1, "wheel \(wheel) vs centre \(drop)", file: file, line: line)
        XCTAssertEqual(wheel.width, wheel.height, accuracy: 1, "the wheel should be square: \(wheel)", file: file, line: line)
    }

    /// The high-five pals on a drop you just reacted to sit in the row's trailing slot: inside the row, clear of the
    /// name and the line under it.
    private func assertHighFiveClear(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let pals = app.descendants(matching: .any)["feed.highFive"].firstMatch
        XCTAssertTrue(pals.waitForExistence(timeout: 3), "the pals should high-five on the drop", file: file, line: line)
        let palsFrame = pals.frame
        let name = app.staticTexts["feed.name"].firstMatch.frame
        let subline = app.staticTexts["feed.subline"].firstMatch.frame
        let screen = app.windows.firstMatch.frame
        XCTAssertFalse(palsFrame.isEmpty, "\(palsFrame)", file: file, line: line)
        XCTAssertFalse(palsFrame.intersects(subline), "high-five \(palsFrame) covers the sub-line \(subline)", file: file, line: line)
        XCTAssertFalse(palsFrame.intersects(name), "high-five \(palsFrame) covers the name \(name)", file: file, line: line)
        XCTAssertLessThanOrEqual(palsFrame.maxX, screen.maxX, "high-five \(palsFrame) runs off the screen \(screen)", file: file, line: line)
    }

    /// Opens the reaction ring on the first drop, sends a 🔥 and catches the high-five mid-pop and at rest.
    private func reactAndCatchHighFive(_ app: XCUIApplication, suffix: String = "") {
        let react = app.buttons["feed.react"].firstMatch
        XCTAssertTrue(react.waitForExistence(timeout: 5))
        react.tap()
        XCTAssertTrue(app.buttons["react.Fire"].waitForExistence(timeout: 3))
        proof("reaction-wheel\(suffix)")
        app.buttons["react.Fire"].tap()
        // The pals pop in and high-five on the drop: mid-pop, then at rest.
        proof("feed-react-mid\(suffix)")
        frames("reaction-high-five\(suffix)", count: 2)
        sleep(1)
        proof("feed-react-rest\(suffix)")
        assertHighFiveClear(app)
        XCTAssertFalse(app.buttons["react.Fire"].exists, "the reaction should land and close the ring")
    }

    private func wait(for condition: String, on element: XCUIElement) {
        let met = XCTNSPredicateExpectation(predicate: NSPredicate(format: condition), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [met], timeout: 5), .completed, "\(element) never met \(condition)")
    }

    /// Hello, then signs in by email. The fake's link opens itself five seconds after it's "sent".
    private func signIn(_ app: XCUIApplication) {
        let start = app.buttons["onboarding.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        frames("onboarding-wave", count: 2)
        start.tap()
        let email = app.textFields["signin.email"].firstMatch
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["signin.apple"].exists)
        proof("onboarding-signin")
        email.tap()
        email.typeText("ari@example.com")
        app.buttons["signin.sendLink"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["signin.sent"].firstMatch.waitForExistence(timeout: 5))
        proof("onboarding-link-sent")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.state == .runningBackgroundSuspended)
        app.activate()
    }

    /// Picks a name and handle; the first handle tried is taken.
    private func pickHandle(_ app: XCUIApplication) {
        let name = app.textFields["profile.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 20))
        name.tap()
        name.typeText("Ari")
        let suggestion = app.buttons["profile.suggestion"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 5), "@ari is taken, so another should be offered")
        proof("onboarding-handle-taken")
        suggestion.tap()
        let save = app.buttons["profile.save"]
        wait(for: "isEnabled == true", on: save)
        proof("onboarding-handle-free")
        save.tap()
    }

    /// First run on your own, with an invite to send and a code to type.
    func testFirstRunSoloThenPalByCode() {
        let app = launch()
        signIn(app)
        pickHandle(app)
        XCTAssertTrue(app.buttons["invite.text"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["invite.share"].exists)
        XCTAssertTrue(app.buttons["duo.solo"].exists)
        proof("onboarding-duo")
        app.buttons["duo.code"].tap()
        let code = app.textFields["pals.code"].firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        code.tap()
        code.typeText("oren4242")
        app.buttons["pals.add"].tap()
        XCTAssertTrue(app.buttons["duo.continue"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["duo.title"].label, "You and Oren are a duo!")
        proof("onboarding-duo-joined")
        app.buttons["duo.continue"].tap()
        app.buttons["onboarding.skipNotify"].tap()
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Feed"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["feed.joined"].firstMatch.waitForExistence(timeout: 5))
        proof("feed-joined")
    }

    /// Me: the profile, the sources, and the switch for counts.
    func testProfileAndSources() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "me"])
        let edit = app.buttons["me.edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        edit.tap()
        let handle = app.textFields["profile.handle"].firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        proof("profile-edit")
        handle.tap()
        handle.typeText("2")
        let save = app.buttons["profile.save"]
        wait(for: "isEnabled == true", on: save)
        save.tap()
        wait(for: "label == '@poopalz_ari2'", on: app.staticTexts["me.handle"])
        for _ in 0..<6 where !app.buttons["me.sources"].isHittable { app.swipeUp() }
        proof("me-account")
        app.buttons["me.sources"].tap()
        XCTAssertTrue(app.staticTexts["Where our health facts come from"].firstMatch.waitForExistence(timeout: 5))
        proof("sources")
    }

    /// Remove, block and report, from a pal's row.
    func testReportingAPal() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "pals"])
        let more = app.buttons["More for Ethan"]
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        if !more.isHittable { app.swipeUp() }
        more.tap()
        let report = app.buttons["Report"]
        XCTAssertTrue(report.waitForExistence(timeout: 5))
        proof("pals-more")
        report.tap()
        let yes = app.buttons["Report and block"]
        XCTAssertTrue(yes.waitForExistence(timeout: 5))
        proof("pals-report")
        yes.tap()
        XCTAssertTrue(more.waitForNonExistence(timeout: 5))
    }

    func testFirstRunWheelDropDetails() {
        let app = launch(["-PoopalzSeedPals", "YES"])
        signIn(app)
        pickHandle(app)
        // The seeded pals are already here, so the duo step greets one.
        let next = app.buttons["duo.continue"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        next.tap()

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

        // The celebration, caught while the pals pop in for the high-five, then at rest.
        frames("celebration-pop", count: 5)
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
        openTab("Me", in: app)
        let count = app.otherElements["me.count"].firstMatch
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        XCTAssertTrue(count.label.contains("Poo Count: 1"), count.label)
    }

    /// Signing in needs the network, and says so.
    func testOfflineSignInSaysWhy() {
        let app = launch(["-PoopalzOffline", "YES"])
        app.buttons["onboarding.start"].tap()
        let email = app.textFields["signin.email"].firstMatch
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        email.tap()
        email.typeText("ari@example.com")
        app.buttons["signin.sendLink"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["signin.failure"].firstMatch.waitForExistence(timeout: 5))
        proof("onboarding-offline")
    }

    /// Screenshots of every main screen, for proof.
    func testMainScreens() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES",
                          "-PoopalzHighFiveSeconds", "30"])
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: 10))
        assertWheelCentred(app)
        proof("wheel")
        // A drag, caught mid-motion: the ring turns, the teal centre and the shadow stay put.
        let drop = app.buttons["wheel.drop"]
        let before = drop.label
        flick(app)
        frames("wheel-drag", count: 3)
        assertWheelCentred(app)
        sleep(3)
        proof("wheel-drag-result")
        let afterDrag = drop.label
        XCTAssertNotEqual(before, afterDrag, "turning the wheel should pick another kind")
        // A tap on a kind, caught mid-snap: that kind turns the short way to the pointer.
        app.otherElements["wheel"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.11, dy: 0.5)).tap()
        frames("wheel-tap", count: 3)
        assertWheelCentred(app)
        sleep(2)
        proof("wheel-tap-result")
        assertWheelCentred(app)
        XCTAssertNotEqual(afterDrag, drop.label, "tapping a kind should pick it")
        XCTAssertTrue(drop.label.hasPrefix("Send #"), drop.label)
        openTab("Feed", in: app)
        XCTAssertTrue(app.buttons["feed.react"].firstMatch.waitForExistence(timeout: 5))
        proof("feed")
        reactAndCatchHighFive(app)
        openTab("Pals", in: app)
        let addButton = app.buttons["pals.addButton"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 5))
        proof("pals")
        addButton.tap()
        XCTAssertTrue(app.buttons["pals.add"].waitForExistence(timeout: 5))
        proof("pals-add")
        app.buttons["pals.addClose"].tap()
        XCTAssertTrue(addButton.waitForExistence(timeout: 5))
        openTab("Me", in: app)
        XCTAssertTrue(app.otherElements["me.count"].firstMatch.waitForExistence(timeout: 5))
        proof("me")
        app.swipeUp()
        proof("me-scrolled")
    }

    /// The app icon on the home screen, then the launch screen as the app opens from it.
    func testLaunchScreenAndHomeIcon() {
        let app = launch(["-PoopalzSkipOnboarding", "YES"])
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: 10))
        app.terminate()
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let icon = springboard.icons["Poopalz"].firstMatch
        XCTAssertTrue(icon.waitForExistence(timeout: 10))
        var pages = 0
        while !icon.isHittable && pages < 5 {
            springboard.swipeLeft()
            pages += 1
        }
        sleep(1)
        proof("home-icon")
        icon.tap()
        frames("launch", count: 5)
        // SpringBoard started this launch, so track it with a fresh handle: the one terminated above doesn't reliably
        // follow it, and a cold launch on a CI runner can take well over 15 s (#39).
        let opened = XCUIApplication(bundleIdentifier: "com.poopalz.app")
        XCTAssertTrue(opened.wait(for: .runningForeground, timeout: 45), "the app should come to the foreground after its icon is tapped")
        // Opened from the icon, the app has no test launch arguments, so it may open on the wheel or on first run.
        let firstScreen = opened.buttons["wheel.drop"].waitForExistence(timeout: 20) || opened.buttons["onboarding.start"].waitForExistence(timeout: 5)
        XCTAssertTrue(firstScreen, "the app should open on the wheel or first run after the launch screen")
        sleep(1)
        proof("launch-after")
    }

    /// The feed at a large accessibility text size: the rows grow, and the high-five still never covers their text.
    func testFeedHighFiveAtLargeText() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzHighFiveSeconds", "30", "-PoopalzTab", "feed",
                          "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        XCTAssertTrue(app.buttons["feed.react"].firstMatch.waitForExistence(timeout: 30))
        proof("feed-large-text")
        reactAndCatchHighFive(app, suffix: "-large-text")
    }

    /// Runs first, while a new simulator is still setting itself up and can lose taps (#42), so it launches on each tab.
    func testEmptyStates() {
        var app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzTab", "feed"])
        XCTAssertTrue(app.staticTexts["All quiet in here"].waitForExistence(timeout: 30))
        proof("feed-empty")
        app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzTab", "pals"])
        XCTAssertTrue(app.staticTexts["No pals yet"].waitForExistence(timeout: 30))
        frames("pals-empty", count: 2)
    }
}
