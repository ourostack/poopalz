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

    /// Taps the copy of something that can be touched. On a slow runner Apple's contact picker can be in the tree twice,
    /// with the copy behind listed first, and `firstMatch` takes that one (run 51203280170).
    private func tapInFront(_ query: XCUIElementQuery, _ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let copies = query.matching(NSPredicate(format: "label == %@", label))
        let end = Date(timeIntervalSinceNow: patience)
        repeat {
            if let front = copies.allElementsBoundByIndex.first(where: { $0.exists && $0.isHittable }) { return front.tap() }
            usleep(250_000)
        } while Date() < end
        XCTFail("no \"\(label)\" that can be tapped (\(copies.count) in the tree)", file: file, line: line)
    }

    /// Opens a tab and waits until it's selected. A test of one tab's screen launches on it instead (`-PoopalzTab`).
    private func openTab(_ name: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let tab = app.tabBars.buttons[name]
        tab.tap()
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: tab)
        XCTAssertEqual(XCTWaiter().wait(for: [selected], timeout: patience), .completed, "the \(name) tab didn't open", file: file, line: line)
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
        XCTAssertTrue(wheel.waitForExistence(timeout: patience))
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
        XCTAssertTrue(pals.waitForExistence(timeout: patience), "the pals should high-five on the drop", file: file, line: line)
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
        XCTAssertTrue(react.waitForExistence(timeout: patience))
        react.tap()
        XCTAssertTrue(app.buttons["react.Fire"].waitForExistence(timeout: patience))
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
        XCTAssertEqual(XCTWaiter().wait(for: [met], timeout: patience), .completed, "\(element) never met \(condition)")
    }

    /// Hello, then the sign-in step, with a phone number or an email typed and a code asked for.
    private func askForCode(_ app: XCUIApplication, to contact: String, button: String, shot: String) {
        let start = app.buttons["onboarding.start"]
        XCTAssertTrue(start.waitForExistence(timeout: patience))
        frames("onboarding-wave", count: 2)
        start.tap()
        let field = app.textFields["signin.contact"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: patience))
        XCTAssertTrue(app.buttons["signin.apple"].exists)
        proof("onboarding-signin")
        field.tap()
        type(contact, into: field)
        let send = app.buttons["signin.send"]
        wait(for: "label == '\(button)'", on: send)
        proof("onboarding-signin-\(shot)")
        send.tap()
        XCTAssertTrue(app.descendants(matching: .any)["signin.sent"].firstMatch.waitForExistence(timeout: patience))
        XCTAssertTrue(app.textFields["signin.code"].firstMatch.waitForExistence(timeout: patience))
        proof("onboarding-code-\(shot)")
    }

    /// Signs in by email. The fake's link opens itself when you come back to the app.
    private func signIn(_ app: XCUIApplication) {
        askForCode(app, to: "ari@example.com", button: "Email me a code", shot: "email")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: patience) || app.state == .runningBackgroundSuspended)
        app.activate()
    }

    /// Picks a name and handle; the first handle tried is taken.
    private func pickHandle(_ app: XCUIApplication) {
        let name = app.textFields["profile.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: patience))
        name.tap()
        type("Ari", into: name)
        let suggestion = app.buttons["profile.suggestion"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: patience), "@ari is taken, so another should be offered")
        proof("onboarding-handle-taken")
        suggestion.tap()
        let save = app.buttons["profile.save"]
        wait(for: "isEnabled == true", on: save)
        proof("onboarding-handle-free")
        save.tap()
    }

    /// A phone number in the same field: a wrong code says so and clears, and the right one goes in by itself.
    func testSignInWithAPhoneNumber() {
        let app = launch()
        askForCode(app, to: "(555) 201-0123", button: "Text me a code", shot: "phone")
        let code = app.textFields["signin.code"].firstMatch
        code.tap()
        code.typeText("000000")
        XCTAssertTrue(app.descendants(matching: .any)["signin.failure"].firstMatch.waitForExistence(timeout: patience))
        proof("onboarding-code-wrong")
        code.tap()
        code.typeText("123456")
        XCTAssertTrue(app.textFields["profile.name"].firstMatch.waitForExistence(timeout: patience))
    }

    /// First run on your own, with an invite to send and a code to type.
    func testFirstRunSoloThenPalByCode() {
        let app = launch()
        signIn(app)
        pickHandle(app)
        let nobody = app.buttons["whoInvited.skip"]
        XCTAssertTrue(nobody.waitForExistence(timeout: patience))
        proof("onboarding-who-invited")
        nobody.tap()
        XCTAssertTrue(app.buttons["invite.text"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.buttons["invite.share"].exists)
        XCTAssertTrue(app.buttons["duo.solo"].exists)
        proof("onboarding-duo")
        app.buttons["duo.code"].tap()
        let code = app.textFields["pals.code"].firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: patience))
        code.tap()
        type("oren4242", into: code)
        app.buttons["pals.add"].tap()
        // The duo moment is when someone who joined is asked about notifications, with their pal's name.
        XCTAssertTrue(app.buttons["onboarding.notify"].waitForExistence(timeout: patience))
        XCTAssertEqual(app.staticTexts["duo.title"].label, "You and Oren are a duo!")
        XCTAssertEqual(app.staticTexts["push.question"].label, "Want to know when Oren drops one?")
        proof("onboarding-duo-joined")
        app.buttons["onboarding.skipNotify"].tap()
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        app.tabBars.buttons["Feed"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["feed.joined"].firstMatch.waitForExistence(timeout: patience))
        proof("feed-joined")
    }

    /// Sending your first invite is when you're asked about notifications, before anyone can join.
    func testTheFirstInviteAsksAboutNotifications() {
        let app = launch()
        signIn(app)
        pickHandle(app)
        let nobody = app.buttons["whoInvited.skip"]
        XCTAssertTrue(nobody.waitForExistence(timeout: patience))
        nobody.tap()
        let share = app.buttons["invite.share"]
        XCTAssertTrue(share.waitForExistence(timeout: patience))
        share.tap()
        let copy = app.descendants(matching: .any)["Copy"].firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: patience))
        copy.tap()
        XCTAssertTrue(app.staticTexts["push.question"].waitForExistence(timeout: patience))
        XCTAssertEqual(app.staticTexts["push.question"].label, "Want to know when your pal joins?")
        sleep(1)
        proof("first-invite-notifications")
        assertPushQuestionFits(app)
        app.buttons["onboarding.skipNotify"].tap()
        XCTAssertTrue(app.staticTexts["push.question"].waitForNonExistence(timeout: patience))
        XCTAssertTrue(app.buttons["duo.solo"].isHittable)
    }

    private func assertPushQuestionFits(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let no = app.buttons["onboarding.skipNotify"].frame
        XCTAssertLessThanOrEqual(no.maxY, app.windows.firstMatch.frame.maxY - 16, "\"Not now\" is cut off", file: file, line: line)
    }

    /// Me: the profile, the sources, and the switch for counts.
    func testProfileAndSources() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "me"])
        let edit = app.buttons["me.edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: patience))
        edit.tap()
        let handle = app.textFields["profile.handle"].firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: patience))
        proof("profile-edit")
        handle.tap()
        type("2", into: handle)
        let save = app.buttons["profile.save"]
        wait(for: "isEnabled == true", on: save)
        save.tap()
        wait(for: "label == '@poopalz_ari2'", on: app.staticTexts["me.handle"])
        for _ in 0..<6 where !app.buttons["me.sources"].isHittable { app.swipeUp() }
        proof("me-account")
        app.buttons["me.sources"].tap()
        XCTAssertTrue(app.staticTexts["Where our health facts come from"].firstMatch.waitForExistence(timeout: patience))
        proof("sources")
    }

    /// Remove, block and report, from a pal's row.
    func testAPhoneWithoutTheLogsKey() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedLog", "YES", "-PoopalzLostKey", "YES", "-PoopalzTab", "me"])
        let startOver = app.buttons["Start over"]
        XCTAssertTrue(startOver.waitForExistence(timeout: patience))
        for _ in 0..<6 where !startOver.isHittable { app.swipeUp(velocity: .slow) }
        proof("backup-needs-key")
        startOver.tap()
        let confirm = app.buttons["Delete the old backup"]
        XCTAssertTrue(confirm.waitForExistence(timeout: patience))
        XCTAssertTrue(app.staticTexts["This deletes the backup you can't open and backs up this phone's log instead. If your old phone still works, copy its key first."].isHittable)
        proof("backup-start-over")
        confirm.tap()
        XCTAssertTrue(app.buttons["me.backedUp"].waitForExistence(timeout: patience))
        proof("backup-on")
        // The note above it went, so the switch may be under the title.
        app.swipeDown(velocity: .slow)
        app.switches["me.backup"].firstMatch.switches.firstMatch.tap()
        let stop = app.buttons["Stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: patience))
        proof("backup-stop")
        stop.tap()
        XCTAssertTrue(app.buttons["me.backedUp"].waitForNonExistence(timeout: patience))
        proof("backup-off")
    }

    /// What tapping Coffee on the widget does.
    func testTheWidgetOpensThePickerForItsKind() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "pals"])
        XCTAssertTrue(app.buttons["pals.addButton"].firstMatch.waitForExistence(timeout: patience))
        app.open(URL(string: "poopalz://drop/coffee")!)
        XCTAssertTrue(app.buttons["picker.all"].firstMatch.waitForExistence(timeout: patience))
        proof("widget-picker")
    }

    /// Somebody updating from an older version is told what others can now see, once.
    func testAnOlderVersionIsToldWhatChanged() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzUpdated", "YES"])
        XCTAssertTrue(app.staticTexts["news.title"].waitForExistence(timeout: patience))
        proof("news")
        app.buttons["news.done"].tap()
        XCTAssertTrue(app.staticTexts["news.title"].waitForNonExistence(timeout: patience))
        XCTAssertTrue(app.buttons["wheel.drop"].isHittable)
    }

    func testReportingAPal() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "pals"])
        let more = app.buttons["More for Ethan"]
        XCTAssertTrue(more.waitForExistence(timeout: patience))
        if !more.isHittable { app.swipeUp() }
        more.tap()
        let report = app.buttons["Report"]
        XCTAssertTrue(report.waitForExistence(timeout: patience))
        proof("pals-more")
        app.buttons["Mute"].tap()
        XCTAssertTrue(app.staticTexts["@ethangoldshitz · Best 🔥 12 · Muted"].waitForExistence(timeout: patience))
        proof("pals-muted")
        more.tap()
        XCTAssertTrue(app.buttons["Unmute"].waitForExistence(timeout: patience))
        report.tap()
        let yes = app.buttons["Report and block"]
        XCTAssertTrue(yes.waitForExistence(timeout: patience))
        proof("pals-report")
        yes.tap()
        XCTAssertTrue(more.waitForNonExistence(timeout: patience))
    }

    func testFirstRunWheelDropDetails() {
        let app = launch(["-PoopalzSeedPals", "YES"])
        signIn(app)
        pickHandle(app)
        // The seeded pals are already here, so the duo step greets one and asks about notifications.
        let skip = app.buttons["onboarding.skipNotify"]
        XCTAssertTrue(skip.waitForExistence(timeout: patience))
        proof("onboarding-notifications")
        skip.tap()

        // The wheel, left where it starts: a spin can land on a 🚨, which is asked about later.
        let drop = app.buttons["wheel.drop"]
        XCTAssertTrue(drop.waitForExistence(timeout: patience))
        drop.tap()

        // Who to tell.
        let send = app.buttons["picker.send"]
        XCTAssertTrue(send.waitForExistence(timeout: patience))
        proof("picker")
        send.tap()

        // The celebration, caught while the pals pop in for the high-five, then at rest.
        frames("celebration-pop", count: 5)
        let flush = app.buttons["celebration.done"]
        XCTAssertTrue(flush.waitForExistence(timeout: patience))
        proof("celebration")
        flush.tap()

        // How it went, once it has. A tap on a shape is the end of it.
        let bristol = app.buttons["bristol.4"]
        XCTAssertTrue(bristol.waitForExistence(timeout: patience))
        proof("how-did-it-go")
        app.buttons["notice.pain"].tap()
        proof("details")
        bristol.tap()
        XCTAssertTrue(bristol.waitForNonExistence(timeout: patience), "one tap should do")

        // Whoever said "not now" is asked once more, after their first drop.
        XCTAssertTrue(app.staticTexts["push.question"].waitForExistence(timeout: patience))
        proof("first-drop-notifications")
        assertPushQuestionFits(app)
        skip.tap()
        XCTAssertTrue(app.staticTexts["push.question"].waitForNonExistence(timeout: patience))

        // It counts on the Me tab.
        openTab("Me", in: app)
        let count = app.otherElements["me.count"].firstMatch
        XCTAssertTrue(count.waitForExistence(timeout: patience))
        XCTAssertTrue(count.label.contains("Poo Count: 1"), count.label)

        // Any poo in the log opens again.
        app.descendants(matching: .any)["me.log"].firstMatch.tap()
        let row = app.buttons["log.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: patience))
        XCTAssertTrue(row.label.contains("Bristol 4"), row.label)
        proof("log")
        row.tap()
        XCTAssertTrue(bristol.waitForExistence(timeout: patience))
        XCTAssertTrue(bristol.isSelected)
        app.buttons["bristol.5"].tap()
        proof("log-details")
        app.buttons["details.done"].tap()
        XCTAssertTrue(bristol.waitForNonExistence(timeout: patience))
        XCTAssertTrue(row.label.contains("Bristol 5"), row.label)
    }

    /// Skipping it twice running stops it opening. The line under the wheel still gets you there.
    func testHowDidItGoStopsAsking() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES"])
        let (drop, send, flush, done) = (app.buttons["wheel.drop"], app.buttons["picker.send"], app.buttons["celebration.done"], app.buttons["details.done"])
        for time in 1...3 {
            XCTAssertTrue(drop.waitForExistence(timeout: patience))
            drop.tap()
            XCTAssertTrue(send.waitForExistence(timeout: patience))
            send.tap()
            XCTAssertTrue(flush.waitForExistence(timeout: patience))
            flush.tap()
            XCTAssertTrue(flush.waitForNonExistence(timeout: patience))
            guard time < 3 else { break }
            XCTAssertTrue(done.waitForExistence(timeout: patience))
            XCTAssertEqual(done.label, "Skip")
            done.tap()
            XCTAssertTrue(done.waitForNonExistence(timeout: patience))
        }
        let line = app.buttons["wheel.howWasIt"]
        XCTAssertTrue(line.waitForExistence(timeout: patience))
        XCTAssertFalse(done.exists)
        proof("how-was-it")
        line.tap()
        XCTAssertTrue(app.buttons["bristol.4"].waitForExistence(timeout: patience))
    }

    /// Signing in needs the network, and says so.
    func testOfflineSignInSaysWhy() {
        let app = launch(["-PoopalzOffline", "YES"])
        app.buttons["onboarding.start"].tap()
        let email = app.textFields["signin.contact"].firstMatch
        XCTAssertTrue(email.waitForExistence(timeout: patience))
        email.tap()
        type("ari@example.com", into: email)
        app.buttons["signin.send"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["signin.failure"].firstMatch.waitForExistence(timeout: patience))
        proof("onboarding-offline")
    }

    /// Screenshots of every main screen, for proof.
    func testMainScreens() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES",
                          "-PoopalzHighFiveSeconds", "600"])
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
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
        XCTAssertTrue(app.buttons["feed.react"].firstMatch.waitForExistence(timeout: patience))
        proof("feed")
        reactAndCatchHighFive(app)
        openTab("Pals", in: app)
        let addButton = app.buttons["pals.addButton"]
        XCTAssertTrue(addButton.waitForExistence(timeout: patience))
        proof("pals")
        addButton.tap()
        XCTAssertTrue(app.buttons["pals.add"].waitForExistence(timeout: patience))
        proof("pals-add")
        app.buttons["pals.addClose"].tap()
        XCTAssertTrue(addButton.waitForExistence(timeout: patience))
        openTab("Me", in: app)
        XCTAssertTrue(app.otherElements["me.count"].firstMatch.waitForExistence(timeout: patience))
        proof("me")
        // Only up around New Year, and for the first days of a month.
        let review = app.buttons["me.review"]
        if review.exists {
            review.tap()
            XCTAssertTrue(app.descendants(matching: .any)["review.share"].firstMatch.waitForExistence(timeout: patience))
            sleep(1)
            proof("review-1")
            for page in 2...5 {
                app.swipeLeft()
                sleep(1)
                proof("review-\(page)")
            }
            XCTAssertFalse(app.descendants(matching: .any)["review.share"].exists, "the map is only for you")
            // From the title, because a swipe on the map or a card isn't a pull on the sheet.
            let title = app.staticTexts["review.title"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            title.press(forDuration: 0.05, thenDragTo: title.withOffset(CGVector(dx: 0, dy: 500)), withVelocity: .fast, thenHoldForDuration: 0)
            wait(for: "isHittable == true", on: review)
        }
        app.swipeUp()
        proof("me-scrolled")
    }

    /// The app icon on the home screen, then the launch screen as the app opens from it.
    func testLaunchScreenAndHomeIcon() {
        let app = launch(["-PoopalzSkipOnboarding", "YES"])
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        app.terminate()
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let icon = springboard.icons["Poopalz"].firstMatch
        XCTAssertTrue(icon.waitForExistence(timeout: patience))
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
        XCTAssertTrue(opened.wait(for: .runningForeground, timeout: patience), "the app should come to the foreground after its icon is tapped")
        // Opened from the icon, the app has no test launch arguments, so it may open on the wheel or on first run.
        let firstScreen = opened.buttons["wheel.drop"].waitForExistence(timeout: patience) || opened.buttons["onboarding.start"].exists
        XCTAssertTrue(firstScreen, "the app should open on the wheel or first run after the launch screen")
        sleep(1)
        proof("launch-after")
    }

    /// Someone asks to be your pal, you show your code, and you text an invite to one contact who hasn't joined yet.
    func testPalsAskingAndWaiting() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "pals"])
        let accept = app.buttons["pals.accept"].firstMatch
        XCTAssertTrue(accept.waitForExistence(timeout: patience))
        proof("pals-request")
        accept.tap()
        XCTAssertTrue(accept.waitForNonExistence(timeout: patience))

        app.buttons["pals.myCode"].firstMatch.tap()
        app.buttons["Show it as a QR code"].firstMatch.tap()
        XCTAssertTrue(app.images["invite.qr"].firstMatch.waitForExistence(timeout: patience))
        proof("pals-qr")
        app.swipeDown(velocity: .fast)

        let text = app.buttons["invite.text"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: patience))
        text.tap()
        // Two of the simulator's own contacts.
        tapInFront(app.staticTexts, "Anna Haro")
        tapInFront(app.staticTexts, "Kate Bell")
        proof("invite-contacts")
        tapInFront(app.buttons, "Done")

        // Kate is already here; Anna isn't.
        let add = app.buttons["Add Kate"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: patience))
        proof("invite-picked")
        add.tap()
        XCTAssertTrue(app.buttons["Asked Kate"].firstMatch.waitForExistence(timeout: patience))
        app.buttons["Text Anna an invite"].firstMatch.tap()
        XCTAssertTrue(app.buttons["picked.done"].waitForExistence(timeout: patience))
        proof("invite-picked-after")
        app.buttons["picked.done"].tap()
        let waiting = app.buttons["Nudge Anna"].firstMatch
        for _ in 0..<4 where !waiting.isHittable { app.swipeUp() }
        XCTAssertTrue(waiting.waitForExistence(timeout: patience))
        proof("pals-waiting")
        XCTAssertTrue(app.buttons["Add Lee"].firstMatch.exists, "Lee is Ethan's pal, so you might know him")
    }

    /// Invites are out: first run says where each person is, going on doesn't cancel them, and My Pals has the same list.
    func testInvitesOutOnFirstRunAndInMyPals() {
        var app = launch(["-PoopalzSeedInvites", "YES"])
        XCTAssertTrue(app.staticTexts["Your invites are out"].waitForExistence(timeout: patience))
        for words in ["Opened your invite", "On Poopalz, hasn't said yes yet", "Invite sent 3 hours ago"] {
            XCTAssertTrue(app.staticTexts[words].firstMatch.waitForExistence(timeout: patience), words)
        }
        proof("onboarding-invites-out")
        app.buttons["Nudge Kim"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Nudged Kim. You can nudge again tomorrow."].firstMatch.waitForExistence(timeout: patience))
        proof("onboarding-invites-nudged")
        for _ in 0..<4 where !app.buttons["duo.code"].isHittable { app.swipeUp() }
        proof("onboarding-invites-out-end")
        app.buttons["duo.code"].tap()
        let code = app.textFields["pals.code"].firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: patience))
        code.tap()
        type("oren4242", into: code)
        app.buttons["pals.add"].tap()
        XCTAssertTrue(app.buttons["onboarding.notify"].waitForExistence(timeout: patience))
        proof("onboarding-one-joined")

        app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzSeedInvites", "YES", "-PoopalzTab", "pals"])
        let yes = app.staticTexts["Said yes. You're pals 🙌"].firstMatch
        XCTAssertTrue(app.buttons["pals.addButton"].firstMatch.waitForExistence(timeout: patience))
        for _ in 0..<5 where !yes.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(yes.waitForExistence(timeout: patience))
        proof("pals-invited")
    }

    /// A pal invited your email, so they're waiting on the find-your-pals step however you got the app.
    func testAnInviteToYourEmailIsWaiting() {
        let app = launch(["-PoopalzInvited", "YES"])
        signIn(app)
        pickHandle(app)
        let accept = app.buttons["duo.accept"].firstMatch
        XCTAssertTrue(accept.waitForExistence(timeout: patience))
        proof("onboarding-invited-by-email")
        XCTAssertTrue(app.switches["findable"].firstMatch.exists)
        app.swipeUp()
        proof("onboarding-invited-by-email-end")
        app.swipeDown()
        accept.tap()
        XCTAssertTrue(app.buttons["onboarding.notify"].waitForExistence(timeout: patience))
        XCTAssertEqual(app.staticTexts["duo.title"].label, "You and Dana are a duo!")
    }

    /// Invited before having the app: the invite page left the link on the clipboard, and first run says who it's from.
    func testAnInviteSurvivesTheInstall() {
        UIPasteboard.general.string = "https://poopalz.com/p/oren4242"
        let app = launch()
        let paste = app.buttons["onboarding.paste"].firstMatch
        XCTAssertTrue(paste.waitForExistence(timeout: patience))
        proof("onboarding-paste")
        paste.tap()
        XCTAssertTrue(app.staticTexts["Oren (@oren) wants to be your pal. You'll each know when the other one goes."].waitForExistence(timeout: patience))
        proof("onboarding-invited")
    }

    /// The feed at a large accessibility text size: the rows grow, and the high-five still never covers their text.
    func testFeedHighFiveAtLargeText() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzHighFiveSeconds", "600", "-PoopalzTab", "feed",
                          "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        XCTAssertTrue(app.buttons["feed.react"].firstMatch.waitForExistence(timeout: patience))
        proof("feed-large-text")
        reactAndCatchHighFive(app, suffix: "-large-text")
    }

    /// On the last row, the ring reaches past the end of the feed.
    func testEveryReactionCanBeReachedOnTheLastRow() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "feed"])
        let last = app.buttons.matching(identifier: "feed.react").element(boundBy: 2)
        XCTAssertTrue(last.waitForExistence(timeout: patience))
        last.tap()
        let ring = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'react.'"))
        XCTAssertTrue(app.buttons["react.Fire"].waitForExistence(timeout: patience))
        let deadline = Date.now + patience
        var reachable: [String] = []
        repeat {
            reachable = ring.allElementsBoundByIndex.filter { $0.isHittable }.map { $0.label }
        } while reachable.count < 10 && Date.now < deadline
        XCTAssertEqual(reachable.count, 10, "Only \(reachable) can be reached")
        XCTAssertTrue(app.buttons["Close reactions"].isHittable)
    }

    /// + brings up the emoji keyboard, on a drop in the feed and in the loo.
    func testAnyEmoji() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "feed"])
        func pick(_ opener: XCUIElement, _ name: String) {
            XCTAssertTrue(opener.waitForExistence(timeout: patience))
            opener.tap()
            let any = app.buttons["react.any"]
            XCTAssertTrue(any.waitForExistence(timeout: patience))
            wait(for: "isHittable == true", on: any)
            any.tap()
            XCTAssertTrue(app.textViews["react.keyboard"].waitForExistence(timeout: patience))
            proof("any-emoji-keyboard-\(name)")
            app.typeText("🦄")
            XCTAssertTrue(any.waitForNonExistence(timeout: patience), "one emoji should do")
        }
        pick(app.buttons["feed.react"].firstMatch, "feed")
        let unicorn = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '🦄'")).firstMatch
        XCTAssertTrue(unicorn.waitForExistence(timeout: patience))
        proof("any-emoji-feed")

        openTab("Drop", in: app)
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        app.buttons["wheel.drop"].tap()
        XCTAssertTrue(app.buttons["picker.send"].waitForExistence(timeout: patience))
        app.buttons["picker.send"].tap()
        pick(app.buttons["play.react"], "loo")
        frames("any-emoji-loo", count: 4)
    }

    /// A picture a pal made shows on the drop, and flies about in the loo.
    func testPictures() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "feed", "-PoopalzPicture", "YES", "-PoopalzCrowd", "5"])
        let picture = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'feed.reaction' AND label BEGINSWITH 'A picture'")).firstMatch
        XCTAssertTrue(picture.waitForExistence(timeout: patience))
        proof("picture-feed")
        openTab("Drop", in: app)
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        app.buttons["wheel.drop"].tap()
        XCTAssertTrue(app.buttons["picker.send"].waitForExistence(timeout: patience))
        app.buttons["picker.send"].tap()
        XCTAssertTrue(app.buttons["play.react"].waitForExistence(timeout: patience))
        frames("picture-loo", count: 6)
    }

    /// With nobody to tell, the thing to do is get somebody.
    func testDroppedWithNoPalsOffersAnInvite() {
        let app = launch(["-PoopalzSkipOnboarding", "YES"])
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        app.buttons["wheel.drop"].tap()
        XCTAssertTrue(app.buttons["picker.send"].waitForExistence(timeout: patience))
        app.buttons["picker.send"].tap()
        XCTAssertTrue(app.buttons["celebration.invite"].waitForExistence(timeout: patience))
        proof("dropped-alone")
    }

    /// Ethan shows you how his went, and you show him yours.
    func testTheInnerBowl() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzBowl", "YES"])
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        app.buttons["wheel.drop"].tap()
        XCTAssertTrue(app.buttons["picker.send"].waitForExistence(timeout: patience))
        app.buttons["picker.send"].tap()
        XCTAssertTrue(app.buttons["celebration.done"].waitForExistence(timeout: patience))
        app.buttons["celebration.done"].tap()
        XCTAssertTrue(app.buttons["notice.bloating"].waitForExistence(timeout: patience))
        app.buttons["notice.bloating"].tap()
        let spicy = app.buttons["ate.spicy"]
        for _ in 0..<4 where !spicy.isHittable { app.swipeUp() }
        spicy.tap()
        let pick = app.buttons["bowl.pick"]
        for _ in 0..<4 where !pick.isHittable { app.swipeUp() }
        proof("bowl-details")
        pick.tap()
        let ethan = app.buttons.matching(identifier: "bowl.pal").element(boundBy: 0)
        XCTAssertTrue(ethan.waitForExistence(timeout: patience))
        XCTAssertFalse(app.buttons.matching(identifier: "bowl.pal").element(boundBy: 2).isEnabled)
        ethan.tap()
        proof("bowl-picker")
        app.buttons["bowl.done"].tap()
        XCTAssertTrue(app.buttons["bowl.shown"].waitForExistence(timeout: patience))
        proof("bowl-shown")
        app.buttons["details.done"].tap()
        XCTAssertTrue(app.buttons["details.done"].waitForNonExistence(timeout: patience))
        app.tabBars.buttons["Feed"].tap()
        let his = app.descendants(matching: .any)["feed.shown"]
        XCTAssertTrue(his.waitForExistence(timeout: patience))
        XCTAssertTrue(his.label.contains("Type 6"))
        proof("bowl-feed")
    }

    /// Drawn while you're sat there, thrown about, and what your poo looks like in the feed.
    func testDrawYourOwn() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzCrowd", "5"])
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        app.buttons["wheel.drop"].tap()
        XCTAssertTrue(app.buttons["picker.send"].waitForExistence(timeout: patience))
        app.buttons["picker.send"].tap()
        XCTAssertTrue(app.buttons["play.react"].waitForExistence(timeout: patience))
        app.buttons["play.react"].tap()
        XCTAssertTrue(app.buttons["react.draw"].waitForExistence(timeout: patience))
        proof("draw-ring")
        app.buttons["react.draw"].tap()
        let paper = app.descendants(matching: .any)["draw.paper"]
        XCTAssertTrue(paper.waitForExistence(timeout: patience))
        XCTAssertFalse(app.buttons["draw.done"].isEnabled)
        func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { paper.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        for (from, to) in [(at(0.2, 0.8), at(0.8, 0.8)), (at(0.3, 0.62), at(0.7, 0.62)), (at(0.4, 0.44), at(0.6, 0.44))] { from.press(forDuration: 0.05, thenDragTo: to) }
        app.buttons["Red"].tap()
        at(0.1, 0.1).press(forDuration: 0.05, thenDragTo: at(0.9, 0.2))
        app.buttons["draw.undo"].tap()
        proof("draw-paper")
        // Changed your mind? It's still there if you change it back.
        app.buttons["draw.close"].tap()
        XCTAssertTrue(paper.waitForNonExistence(timeout: patience))
        app.buttons["react.draw"].tap()
        XCTAssertTrue(paper.waitForExistence(timeout: patience))
        XCTAssertTrue(app.buttons["draw.done"].isEnabled)
        app.buttons["draw.done"].tap()
        XCTAssertTrue(paper.waitForNonExistence(timeout: patience))
        frames("draw-loo", count: 6)
        app.buttons["celebration.done"].tap()
        let badges = app.descendants(matching: .any)["details.badges"].firstMatch
        XCTAssertTrue(badges.waitForExistence(timeout: patience))
        XCTAssertTrue(badges.label.contains("Poocasso"), badges.label)
        proof("badge-new")
        app.buttons["details.done"].tap()
        XCTAssertTrue(app.buttons["details.done"].waitForNonExistence(timeout: patience))
        app.tabBars.buttons["Me"].tap()
        let badge = app.buttons["badge.poocasso"]
        for _ in 0..<6 where !badge.isHittable { app.swipeUp() }
        XCTAssertEqual(badge.label, "Poocasso, got it")
        XCTAssertEqual(app.buttons["badge.regulars"].label, "Regulars, not yet")
        app.buttons["badge.regulars"].tap()
        XCTAssertTrue(app.staticTexts["badge.how"].waitForExistence(timeout: patience))
        proof("badges")
    }

    /// The line your pals get is there before you send. Leave it, roll another, or write your own.
    func testSomethingsBrewing() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES"])
        app.open(URL(string: "poopalz://drop/warning")!)
        XCTAssertTrue(app.buttons["picker.send"].waitForExistence(timeout: patience))
        app.buttons["picker.send"].tap()
        let landed = app.buttons["brewing.landed"]
        XCTAssertTrue(landed.waitForExistence(timeout: patience))
        proof("brewing-waiting")
        landed.tap()
        let pizza = app.buttons["meToo.pizza"]
        XCTAssertTrue(pizza.waitForExistence(timeout: patience))
        XCTAssertFalse(app.buttons["meToo.warning"].exists)
        proof("brewing-what-is-it")
        pizza.tap()
        wait(for: "label == 'Flush 🚽'", on: app.buttons["celebration.done"])
        XCTAssertFalse(landed.exists)
        proof("brewing-landed")
    }

    func testYourOwnWords() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES"])
        func open() {
            openTab("Drop", in: app)
            XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
            app.buttons["wheel.drop"].tap()
            XCTAssertTrue(app.buttons["line.text"].waitForExistence(timeout: patience))
        }
        open()
        let first = app.buttons["line.text"].label
        proof("own-words-ours")
        app.buttons["line.another"].tap()
        wait(for: "label != '\(first.replacingOccurrences(of: "'", with: "\\'"))'", on: app.buttons["line.text"])
        app.buttons["line.text"].tap()
        let field = app.textFields["line.own"]
        XCTAssertTrue(field.waitForExistence(timeout: patience))
        type("Avada cadabra", into: field)
        proof("own-words-writing")
        app.typeText("\n")
        wait(for: "isHittable == true", on: app.buttons["picker.send"])
        app.buttons["picker.send"].tap()
        let flush = app.buttons["celebration.done"]
        XCTAssertTrue(flush.waitForExistence(timeout: patience))
        flush.tap()
        let done = app.buttons["details.done"]
        XCTAssertTrue(done.waitForExistence(timeout: patience))
        done.tap()
        openTab("Feed", in: app)
        XCTAssertTrue(app.staticTexts["feed.words"].firstMatch.waitForExistence(timeout: patience))
        proof("own-words-feed")
        // A pal's can be reported from where you read them.
        let theirs = app.staticTexts.matching(identifier: "feed.words").element(boundBy: 1)
        XCTAssertTrue(theirs.waitForExistence(timeout: patience))
        theirs.press(forDuration: 1.2)
        let report = app.buttons["Report"]
        XCTAssertTrue(report.waitForExistence(timeout: patience))
        proof("own-words-report")
        report.tap()
        XCTAssertTrue(app.buttons["Report and block"].waitForExistence(timeout: patience))
        proof("own-words-report-ask")
        app.buttons["Cancel"].firstMatch.tap()
        open()
        app.buttons["line.text"].tap()
        XCTAssertTrue(app.buttons["line.last"].firstMatch.waitForExistence(timeout: patience))
        proof("own-words-again")
    }

    /// Left open, the feed's times keep up by themselves.
    func testTheFeedsClockKeepsUp() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "feed"])
        let line = app.staticTexts["feed.subline"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: patience))
        let before = line.label
        XCTAssertTrue(before.contains("minutes ago"), before)
        let deadline = Date.now + 60 + patience
        while line.label == before, Date.now < deadline { sleep(2) }
        XCTAssertNotEqual(line.label, before)
        XCTAssertTrue(line.label.contains("minutes ago"), line.label)
    }

    /// Runs first, while a new simulator is still setting itself up and can lose taps (#42), so it launches on each tab.
    func testEmptyStates() {
        var app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzTab", "feed"])
        XCTAssertTrue(app.staticTexts["All quiet in here"].waitForExistence(timeout: patience))
        proof("feed-empty")
        app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzTab", "pals"])
        XCTAssertTrue(app.buttons["invite.text"].firstMatch.waitForExistence(timeout: patience))
        frames("pals-empty", count: 2)
    }
}
