import CoreLocation
import XCTest
import notify

/// First run → the wheel → a drop → private details, against the in-memory fake API.
final class FirstDropUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// First run's last page, "pooping?", has a test of its own.
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzReadyMade", "NO"] + extra
        app.launch()
        return app
    }

    /// Taps the copy of something that can be touched. On a slow runner Apple's contact picker can be in the tree twice,
    /// with the copy behind listed first, and `firstMatch` takes that one (run 51203280170). A tab can be there twice too
    /// (run 52695016385).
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
        tapInFront(app.tabBars.buttons, name, file: file, line: line)
        let tabs = app.tabBars.buttons.matching(NSPredicate(format: "label == %@", name))
        let end = Date(timeIntervalSinceNow: patience)
        repeat {
            if tabs.allElementsBoundByIndex.contains(where: { $0.exists && $0.isSelected }) { return }
            usleep(250_000)
        } while Date() < end
        XCTFail("the \(name) tab didn't open", file: file, line: line)
    }

    /// iOS can suspend it before anything here sees it running in the background.
    private func waitUntilAway(_ app: XCUIApplication, _ words: String = "it's still in front", line: UInt = #line) {
        let end = Date.now + patience
        while app.state == .runningForeground, Date.now < end { _ = app.wait(for: .runningBackground, timeout: 1) }
        XCTAssertTrue([.runningBackground, .runningBackgroundSuspended].contains(app.state), "\(words): state \(app.state.rawValue)", line: line)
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

    /// The wheel and its window share one middle, and Send is straight under it.
    private func assertWheelCentred(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let wheel = app.otherElements["wheel"].firstMatch.frame
        let drop = app.buttons["wheel.drop"].frame
        let window = app.descendants(matching: .any)["wheel.poo"].firstMatch.frame
        XCTAssertEqual(wheel.midX, drop.midX, accuracy: 1, "wheel \(wheel) vs Send \(drop)", file: file, line: line)
        XCTAssertEqual(wheel.midX, window.midX, accuracy: 1, "wheel \(wheel) vs window \(window)", file: file, line: line)
        XCTAssertEqual(wheel.midY, window.midY, accuracy: 1, "wheel \(wheel) vs window \(window)", file: file, line: line)
        XCTAssertGreaterThan(drop.minY, window.midY, "Send covers whoever's in the window", file: file, line: line)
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

    /// The one on the sign-in screen looked right and did nothing.
    func testBothPrivacyLinksOpenThePage() {
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        func opens(_ link: XCUIElement, _ name: String) {
            safari.terminate()
            link.tap()
            XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 60), "\(name) should open the privacy page")
        }
        var app = launch()
        XCTAssertTrue(app.buttons["onboarding.start"].waitForExistence(timeout: patience))
        app.buttons["onboarding.start"].tap()
        let signIn = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'How we handle your data' AND (elementType == %d OR elementType == %d)", XCUIElement.ElementType.link.rawValue, XCUIElement.ElementType.button.rawValue)).firstMatch
        XCTAssertTrue(signIn.waitForExistence(timeout: patience))
        opens(signIn, "How we handle your data")

        app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzTab", "me"])
        let me = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Privacy at Poopalz'")).firstMatch
        XCTAssertTrue(app.buttons["Me"].firstMatch.waitForExistence(timeout: patience))
        if app.buttons["me.settings"].waitForExistence(timeout: 5) { app.buttons["me.settings"].tap() }
        for _ in 0..<12 where !me.isHittable { app.swipeUp() }
        opens(me, "Privacy at Poopalz")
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
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: patience))
        proof("onboarding-code-\(shot)")
        XCTAssertTrue(app.buttons["signin.back"].isHittable, "the number pad shouldn't cover the way out")
    }

    /// Signs in by email. The fake's link opens itself when you come back to the app.
    private func signIn(_ app: XCUIApplication) {
        askForCode(app, to: "ari@example.com", button: "Email me a code", shot: "email")
        XCUIDevice.shared.press(.home)
        waitUntilAway(app)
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
        // It starts on, and you can turn it off without leaving.
        let findable = app.switches["findable"].firstMatch
        XCTAssertEqual(findable.value as? String, "1", "pals can find you unless you turn it off")
        // With the keyboard up, and without scrolling.
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        let keys = app.keyboards.firstMatch.frame.minY
        wait(for: "isHittable == true", on: save)
        XCTAssertLessThanOrEqual(save.frame.maxY, keys, "the keyboard covers \"That's me\"")
        XCTAssertLessThanOrEqual(findable.frame.maxY, keys, "the keyboard covers \"Let pals find me\"")
        proof("onboarding-findable")
        save.tap()
    }

    func testReopeningFirstRunWithoutAListDoesNotSayYouHaveNoPals() {
        let app = reopenFirstRunBeforeTheListComes(["-PoopalzSeedPals", "YES"])
        proof("onboarding-pals-unknown")
        letTheListCome()
        XCTAssertTrue(app.staticTexts["Bring your pals"].waitForNonExistence(timeout: patience))
        XCTAssertFalse(app.staticTexts["Who's your number two?"].exists)
    }

    /// Once the list has come and nobody is on it, first run says so.
    func testFirstRunAsksForANumberTwoOnceItKnowsYouHaveNone() {
        let app = reopenFirstRunBeforeTheListComes([])
        letTheListCome()
        XCTAssertTrue(app.staticTexts["Who's your number two?"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.buttons["Pick your pals"].exists)
        XCTAssertTrue(app.buttons["Go solo for now"].exists)
    }

    private func reopenFirstRunBeforeTheListComes(_ pals: [String]) -> XCUIApplication {
        let held = XCTDarwinNotificationExpectation(notificationName: "com.poopalz.answersHeld")
        let app = launch(pals + ["-PoopalzHoldAnswers", "YES"])
        signIn(app)
        pickHandle(app)
        XCTAssertEqual(XCTWaiter().wait(for: [held], timeout: patience), .completed)
        app.terminate()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzHoldAnswers", "YES"] + pals
        app.launch()
        XCTAssertTrue(app.staticTexts["Bring your pals"].waitForExistence(timeout: patience))
        XCTAssertFalse(app.staticTexts["Who's your number two?"].exists)
        XCTAssertFalse(app.buttons["Pick your pals"].exists)
        XCTAssertFalse(app.buttons["Go solo for now"].exists)
        waitUntilStill([app.staticTexts["Bring your pals"].firstMatch])
        return app
    }

    private func letTheListCome() {
        let went = XCTDarwinNotificationExpectation(notificationName: "com.poopalz.answersWent")
        notify_post("com.poopalz.letAnswersGo")
        XCTAssertEqual(XCTWaiter().wait(for: [went], timeout: patience), .completed)
    }

    /// A phone number in the same field: a wrong code says so and clears, another can go half a
    /// minute after the first, and the right one goes in by itself.
    func testSignInWithAPhoneNumber() {
        let app = launch()
        askForCode(app, to: "(555) 201-0123", button: "Text me a code", shot: "phone")
        let code = app.textFields["signin.code"].firstMatch
        code.tap()
        code.typeText("000000")
        XCTAssertTrue(app.descendants(matching: .any)["signin.failure"].firstMatch.waitForExistence(timeout: patience))
        proof("onboarding-code-wrong")
        // It counts down to when another can go, and gets there.
        wait(for: "label == 'Send it again' AND isEnabled == true", on: app.buttons["signin.resend"])
        code.tap()
        code.typeText("123456")
        XCTAssertTrue(app.textFields["profile.name"].firstMatch.waitForExistence(timeout: patience))
        let words = app.switches["findable"].firstMatch.label
        XCTAssertTrue(words.contains("People who have your number, and your pals' pals, can find you"), words)
        wait(for: "isHittable == true", on: app.buttons["profile.save"])
        // The keyboard comes up by itself, and the mascot makes way for it.
        wait(for: "hasKeyboardFocus == true", on: app.textFields["profile.name"].firstMatch)
        let keys = app.keyboards.firstMatch, title = app.staticTexts["What should your pals call you?"].firstMatch
        XCTAssertTrue(keys.waitForExistence(timeout: patience))
        waitUntilStill([keys, title])
        proof("onboarding-findable-phone")
        XCTAssertLessThanOrEqual(app.buttons["profile.save"].frame.maxY, keys.frame.minY, "the keyboard covers \"That's me\"")
        // Down to the title, because first run covers what's behind the clock: a mascot that stayed shows below that.
        XCTAssertGreaterThan(title.frame.minY, 48, "the title is behind the clock")
        assertMiddleIsPlain(app, to: title.frame.minY - 2, named: "your name: something shows above the title")
    }

    /// Waits until nothing has moved for a second and a half: a frame can be in its last place before the picture is.
    private func waitUntilStill(_ elements: [XCUIElement], file: StaticString = #filePath, line: UInt = #line) {
        let end = Date(timeIntervalSinceNow: patience)
        var last: [CGRect] = [], still = 0
        while Date() < end {
            let now = elements.map { $0.frame }
            still = now == last ? still + 1 : 0
            if still == 3 { return }
            last = now
            usleep(500_000)
        }
        XCTFail("the page never stopped moving", file: file, line: line)
    }

    /// From the top of the screen down to `bottom`, the middle shows only the page. The clock and battery are to its sides.
    private func assertMiddleIsPlain(_ app: XCUIApplication, to bottom: CGFloat, named name: String, file: StaticString = #filePath, line: UInt = #line) {
        let middle = app.windows.firstMatch.frame.midX
        for x in [middle - 20, middle, middle + 20] {
            assertOneColour(app, x: x, from: 1, to: bottom, named: name, file: file, line: line)
        }
    }

    /// In the largest text a first-run step is taller than the screen, and what scrolls off the top stays out of the clock's way.
    func testFirstRunScrollsClearOfTheClock() {
        continueAfterFailure = true
        let app = launch(["-PoopalzSeedInvites", "YES", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(app.staticTexts["Your invites are out"].waitForExistence(timeout: patience))
        for swipe in 1...3 {
            app.swipeUp(velocity: .slow)
            proof("onboarding-largest-text-\(swipe)")
            // The notch and the Dynamic Island both end by 48 points.
            assertMiddleIsPlain(app, to: 48, named: "swipe \(swipe): something shows behind the clock")
        }
    }

    /// First run on your own, with an invite to send and a code to type.
    func testFirstRunSoloThenPalByCode() {
        let app = launch()
        signIn(app)
        pickHandle(app)
        XCTAssertTrue(app.buttons["invite.text"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.buttons["duo.solo"].isHittable)
        proof("onboarding-duo")
        app.buttons["duo.another"].tap()
        XCTAssertTrue(app.buttons["invite.share"].waitForExistence(timeout: patience))
        proof("onboarding-duo-another-way")
        app.buttons["duo.code"].tap()
        let code = app.textFields["pals.code"].firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: patience))
        code.tap()
        type("nina4242", into: code)
        app.buttons["pals.add"].tap()
        // The duo moment is when someone who joined is asked about notifications, with their pal's name.
        XCTAssertTrue(app.buttons["onboarding.notify"].waitForExistence(timeout: patience))
        XCTAssertEqual(app.staticTexts["duo.title"].label, "You and Nina are a duo!")
        XCTAssertEqual(app.staticTexts["push.question"].label, "Want to know when Nina drops one?")
        proof("onboarding-duo-joined")
        app.buttons["onboarding.skipNotify"].tap()
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        app.tabBars.buttons["Feed"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["feed.joined"].firstMatch.waitForExistence(timeout: patience))
        proof("feed-joined")
    }

    /// The last page of first run is whole on the screen, stays until it's answered, and is never seen again.
    @MainActor func testFirstRunEndsByOfferingPooping() {
        let app = XCUIApplication()
        let asNew = ["-PoopalzFakeAPI", "YES", "-PoopalzSeedInvites", "YES", "-PoopalzPings", "never_asked", "-PoopalzReadyMade", "YES"]
        app.launchArguments = asNew + ["-PoopalzReset", "YES"]
        app.launch()
        let solo = app.buttons["duo.solo"]
        XCTAssertTrue(solo.waitForExistence(timeout: patience))
        solo.tap()
        XCTAssertTrue(app.buttons["pooping.pings"].waitForExistence(timeout: patience), "nobody asked for pings")
        assertAllShows(app, "pooping.pings", as: "first-run-pooping-pings")
        app.buttons["pooping.pings"].tap()
        XCTAssertTrue(app.buttons["pooping.add"].waitForExistence(timeout: patience), "a yes to pings didn't lead to the steps")
        assertAllShows(app, "pooping.add", as: "first-run-pooping")
        app.buttons["pooping.add"].tap()
        waitUntilAway(app, "Shortcuts didn't open")

        // iOS can close Poopalz while they're there.
        app.terminate()
        app.launchArguments = asNew.map { $0 == "never_asked" ? "on" : $0 }
        app.launch()
        XCTAssertTrue(app.buttons["pooping.run"].waitForExistence(timeout: patience), "it didn't come back to the page")
        assertAllShows(app, "pooping.again", as: "first-run-pooping-back")
        // What Shortcuts opens when "Run it once" didn't run. Not everybody has it by then, so it says both ways on.
        app.open(URL(string: "poopalz://pooping/failed")!)
        let result = app.staticTexts["pooping.result"]
        XCTAssertTrue(result.waitForExistence(timeout: patience), "it doesn't say how the run went")
        XCTAssertTrue(result.label.hasPrefix("That didn’t run."), result.label)
        assertAllShows(app, "pooping.again", as: "first-run-pooping-failed")
        XCTAssertFalse(app.buttons["pooping.done"].exists)
        // It ran, and nothing showed.
        app.open(URL(string: "poopalz://pooping/worked")!)
        wait(for: "label BEGINSWITH 'The shortcut ran, but'", on: result)
        assertAllShows(app, "pooping.again", as: "first-run-pooping-quiet")
        XCTAssertFalse(app.buttons["pooping.done"].exists)

        app.terminate()
        app.launchArguments += ["-PoopalzRanPooping", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["pooping.run"].waitForExistence(timeout: patience), "a run that didn't work ended the offer")
        app.open(URL(string: "poopalz://pooping/worked")!)
        let done = app.buttons["pooping.done"]
        XCTAssertTrue(done.waitForExistence(timeout: patience), "it ran, and there's no way on")
        XCTAssertEqual(app.staticTexts["pooping.title"].label, "It runs! Is Automation on?")
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'asks by itself'")).count, 1, "it's said once, on the page")
        for old in ["Allow", "get that far"] {
            XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", old)).firstMatch.exists, "it works, and it still says \(old)")
        }
        assertAllShows(app, "pooping.automation", over: "pooping.done", as: "first-run-pooping-worked")
        // Its button leads to Shortcuts, where iOS can close Poopalz again.
        app.terminate()
        app.launch()
        XCTAssertTrue(done.waitForExistence(timeout: patience), "it forgot that it worked")
        assertAllShows(app, "pooping.automation", over: "pooping.done", as: "first-run-pooping-worked-back")
        done.tap()
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'asks by itself'")).firstMatch.waitForExistence(timeout: 4),
                       "the wheel says it again")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        XCTAssertFalse(app.staticTexts["pooping.title"].exists)
    }

    /// Kim joins while you're in another app. It's said once, over the page that ends first run and over the tabs.
    @MainActor func testAPalJoiningIsSaidOverWhateverIsUp() {
        for page in ["pooping.notNow", "wheel.drop"] {
            let app = XCUIApplication()
            app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSeedInvites", "YES", "-PoopalzJoinsAway", "YES", "-PoopalzPings", "on",
                                   "-PoopalzReadyMade", page == "pooping.notNow" ? "YES" : "NO"]
            app.launch()
            let solo = app.buttons["duo.solo"]
            XCTAssertTrue(solo.waitForExistence(timeout: patience))
            solo.tap()
            XCTAssertTrue(app.buttons[page].waitForExistence(timeout: patience))
            // Not the Home button: a shut Duo's simulator can stay where it was.
            XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate()
            waitUntilAway(app)
            app.activate()
            let joined = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Kim joined!'")).firstMatch
            XCTAssertTrue(joined.waitForExistence(timeout: patience), "\(page): nobody said Kim joined")
            // It slides in from off the screen, and asking whether it can be tapped while it moves fails the test (#335).
            let place = waitUntilStill(joined)
            XCTAssertTrue(app.frame.contains(place) && joined.isHittable, "\(page): \(place) can't all be seen")
            proof("joined-over-\(page)")
            XCTAssertTrue(joined.waitForNonExistence(timeout: patience))
            if page == "pooping.notNow" {
                app.buttons[page].tap()
                XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
                XCTAssertFalse(joined.waitForExistence(timeout: 3), "said twice")
            }
            app.terminate()
        }
    }

    /// In the largest text it scrolls, and every button can still be reached with "Not now" in view.
    @MainActor func testFirstRunOffersPoopingInTheLargestText() {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSeedInvites", "YES", "-PoopalzPings", "never_asked", "-PoopalzReadyMade", "YES",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        func reach(_ id: String) {
            let button = app.buttons[id], notNow = app.buttons["pooping.notNow"]
            XCTAssertTrue(button.waitForExistence(timeout: patience), id)
            // On a shut Duo one swipe can carry it past the top.
            for _ in 0..<16 where !button.isHittable || button.frame.maxY > notNow.frame.minY {
                if button.frame.minY < 0 { app.swipeDown(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
            }
            waitUntilStill(button)
            proof("largest-text-\(id)")
            XCTAssertTrue(button.isHittable && button.frame.maxY <= notNow.frame.minY, "\(id) can't be reached")
            XCTAssertTrue(notNow.isHittable, "\(id): no way on")
        }
        let solo = app.buttons["duo.solo"]
        XCTAssertTrue(solo.waitForExistence(timeout: patience))
        for _ in 0..<12 where !solo.isHittable { app.swipeUp(velocity: .slow) }
        solo.tap()
        reach("pooping.pings")
        app.buttons["pooping.pings"].tap()
        reach("pooping.add")
        app.buttons["pooping.add"].tap()
        waitUntilAway(app, "Shortcuts didn't open")
        app.activate()
        XCTAssertTrue(app.buttons["pooping.run"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.staticTexts["pooping.title"].isHittable, "it came back partway down the page")
        reach("pooping.run")
        reach("pooping.again")
        app.buttons["pooping.notNow"].tap()
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
    }

    /// From the title to `last`, with the way on under it. Nor does it say how often it asks, which may change.
    @MainActor private func assertAllShows(_ app: XCUIApplication, _ last: String, over way: String = "pooping.notNow", as name: String) {
        waitUntilStill(app.buttons[last])
        proof(name)
        let title = app.staticTexts["pooping.title"], on = app.buttons[way], card = app.buttons[last]
        XCTAssertGreaterThanOrEqual(title.frame.minY, 20, "\(name): the title is behind the clock")
        XCTAssertLessThan(card.frame.maxY, on.frame.minY, "\(name): it runs behind the way on")
        XCTAssertTrue(card.isHittable && on.isHittable, name)
        for often in ["once a day", "in the morning", "you usually go"] {
            XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", often)).firstMatch.exists, "\(name): it says \(often)")
        }
        XCTAssertFalse(app.scrollViews["pooping.scrolls"].exists, "\(name): it has to scroll")
    }

    /// Sending your first invite is when you're asked about notifications, before anyone can join.
    @MainActor func testTheFirstInviteAsksAboutNotifications() {
        let app = launch()
        signIn(app)
        pickHandle(app)
        let another = app.buttons["duo.another"]
        XCTAssertTrue(another.waitForExistence(timeout: patience))
        another.tap()
        let share = app.buttons["invite.share"]
        XCTAssertTrue(share.waitForExistence(timeout: patience))
        share.tap()
        copyFromTheShareSheet(app, patience: patience)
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
        wait(for: "label == '@robinflush2'", on: app.staticTexts["me.handle"])
        for _ in 0..<6 where !app.buttons["me.sources"].isHittable { app.swipeUp() }
        proof("me-account")
        app.buttons["me.sources"].tap()
        XCTAssertTrue(app.staticTexts["Where our health facts come from"].firstMatch.waitForExistence(timeout: patience))
        proof("sources")
    }

    /// Everything that left Me is one tap away.
    func testSettingsHasTheSwitchesAndTheWayOut() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES", "-PoopalzTab", "me"])
        let settings = app.buttons["me.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: patience))
        XCTAssertTrue(settings.isHittable, "Settings is on Me without scrolling")
        XCTAssertFalse(app.staticTexts["Badges"].exists, "no badges yet, so no card")
        proof("me")
        settings.tap()
        XCTAssertTrue(app.switches["me.backup"].firstMatch.waitForExistence(timeout: patience))
        for id in ["findable", "me.telemetry"] { XCTAssertTrue(app.switches[id].firstMatch.exists, id) }
        proof("settings")

        // Both ways back, and a swipe on Me itself leaves Me working.
        let window = app.windows.firstMatch
        // The page follows the finger only once the home screen has let go of the touch: 0.1 s here, but 0.33 s on a slow
        // Mac (#267). At the usual 500 points a second that left the page about halfway, so it slid back.
        func swipeFromTheEdge(to end: Double = 0.9, _ speed: XCUIGestureVelocity = 200) {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.6))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: end, dy: 0.6)), withVelocity: speed, thenHoldForDuration: 0)
        }
        app.buttons["bar.back"].tap()
        XCTAssertTrue(app.switches["me.backup"].firstMatch.waitForNonExistence(timeout: patience), "Back should leave Settings")
        settings.tap()
        XCTAssertTrue(app.switches["me.backup"].firstMatch.waitForExistence(timeout: patience))
        swipeFromTheEdge()
        XCTAssertTrue(app.switches["me.backup"].firstMatch.waitForNonExistence(timeout: patience), "a swipe should leave Settings")
        swipeFromTheEdge()
        settings.tap()
        XCTAssertTrue(app.switches["me.backup"].firstMatch.waitForExistence(timeout: patience), "Settings should open after a swipe on Me")

        for id in ["me.signOut", "Delete all log data", "me.deleteAccount"] {
            for _ in 0..<4 where !app.buttons[id].isHittable { app.swipeUp() }
            XCTAssertTrue(app.buttons[id].isHittable, id)
        }
        let counting = app.switches["me.telemetry"].firstMatch
        for _ in 0..<4 where !counting.isHittable { app.swipeUp() }
        XCTAssertTrue(counting.isHittable, "the switch is at the end")
        proof("settings-end")
        for _ in 0..<4 where !app.buttons["me.deleteAccount"].isHittable { app.swipeDown() }
        app.buttons["me.deleteAccount"].tap()
        XCTAssertTrue(app.staticTexts["Delete your account?"].waitForExistence(timeout: patience))
    }

    /// Remove, block and report, from a pal's row.
    func testAPhoneWithoutTheLogsKey() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedLog", "YES", "-PoopalzLostKey", "YES", "-PoopalzTab", "me"])
        // Said on Me, put right in Settings.
        let trouble = app.buttons["me.backupTrouble"]
        XCTAssertTrue(trouble.waitForExistence(timeout: patience))
        proof("me-backup-trouble")
        trouble.tap()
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
        let stop = app.buttons["Stop"]
        flip(app.switches["me.backup"].firstMatch, in: app, toBring: stop, "Poopalz should ask before it stops the backup")
        proof("backup-stop")
        stop.tap()
        XCTAssertTrue(app.buttons["me.backedUp"].waitForNonExistence(timeout: patience))
        proof("backup-off")
    }

    /// What tapping Coffee on the widget does. It never sends.
    func testTheWidgetTurnsTheWheelToItsKind() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "pals"])
        XCTAssertTrue(app.buttons["pals.addButton"].firstMatch.waitForExistence(timeout: patience))
        app.open(URL(string: "poopalz://drop/coffee")!)
        let drop = app.buttons["wheel.drop"]
        XCTAssertTrue(drop.waitForExistence(timeout: patience))
        wait(for: "label == 'Send, with #coffee'", on: drop)
        // With the wheel already up, too.
        app.open(URL(string: "poopalz://drop/gassy")!)
        wait(for: "label == 'Send, with #gassy'", on: drop)
        proof("widget-kind")
        XCTAssertFalse(app.buttons["celebration.done"].waitForExistence(timeout: 2), "the widget sent something")
    }

    /// An old invite link says so on the page, with a sheet up or not, and never asks to add anyone.
    func testADeadInviteSaysSo() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "pals"])
        XCTAssertTrue(app.buttons["pals.addButton"].firstMatch.waitForExistence(timeout: patience))
        let note = app.staticTexts["This invite has gone down the drain"].firstMatch
        tapLink("poopalz://p/goneaway", until: note)
        XCTAssertFalse(app.staticTexts["Add a pal?"].exists)
        proof("dead-invite")
        app.buttons["Dismiss"].firstMatch.tap()
        XCTAssertTrue(note.waitForNonExistence(timeout: patience))
        // Whatever is up would cover it: a sheet, or a question.
        let add = app.buttons["pals.addButton"].firstMatch
        add.tap()
        XCTAssertTrue(app.textFields["pals.code"].firstMatch.waitForExistence(timeout: patience))
        openDeadInvite(app)
        XCTAssertFalse(app.textFields["pals.code"].firstMatch.isHittable)
        app.buttons["Dismiss"].firstMatch.tap()
        let code = app.buttons["pals.myCode"].firstMatch
        for _ in 0..<4 where !code.isHittable { app.swipeUp(velocity: .slow) }
        code.tap()
        app.buttons["Get a new link"].firstMatch.tap()
        let question = app.staticTexts["Get a new link?"].firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: patience))
        openDeadInvite(app)
        XCTAssertTrue(question.waitForNonExistence(timeout: patience))
        // One that works gets its question the same way.
        add.tap()
        XCTAssertTrue(app.textFields["pals.code"].firstMatch.waitForExistence(timeout: patience))
        let offer = app.staticTexts["Add a pal?"].firstMatch
        tapLink("poopalz://p/nina4242", until: offer)
        wait(for: "isHittable == true", on: offer)
    }

    /// In the largest text the note is taller than some screens, so it scrolls with the step.
    func testADeadInviteInTheLargestText() {
        let app = launch(["-PoopalzSeedInvites", "YES", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(app.staticTexts["Your invites are out"].waitForExistence(timeout: patience))
        app.swipeUp()
        openDeadInvite(app)
        XCTAssertTrue(app.buttons["Dismiss"].firstMatch.isHittable)
        proof("dead-invite-largest-text")
        let solo = app.buttons["duo.solo"].firstMatch
        for _ in 0..<20 where !solo.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(solo.isHittable, "the step can't be reached under the note")
    }

    /// Opens a link as if tapped in a text, with the app as it was left, and waits for what it brings. `app.open` would start the app over.
    private func tapLink(_ link: String, until shown: XCUIElement) {
        XCUIDevice.shared.system.open(URL(string: link)!)
        // Some versions of iOS ask first, however late on a slow machine.
        let yes = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"].firstMatch
        let end = Date().addingTimeInterval(patience)
        var answered = false
        while !shown.waitForExistence(timeout: 1), Date() < end { if !answered, yes.exists { yes.tap(); answered = true } }
        XCTAssertTrue(shown.exists, "\(link) never got there")
    }

    /// Opens an old invite link and waits until the note can be touched.
    private func openDeadInvite(_ app: XCUIApplication) {
        let note = app.staticTexts["This invite has gone down the drain"].firstMatch
        tapLink("poopalz://p/goneaway", until: note)
        wait(for: "isHittable == true", on: note)
    }

    /// The same in first run: over the keyboard with your name half typed, and over the sheet on the pals step.
    func testADeadInviteSaysSoInFirstRun() {
        let app = launch()
        signIn(app)
        let name = app.textFields["profile.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: patience))
        name.tap()
        type("Ari", into: name)
        openDeadInvite(app)
        XCTAssertEqual(name.value as? String, "Ari", "what you typed stays")
        proof("dead-invite-name")
        app.buttons["Dismiss"].firstMatch.tap()
        let suggestion = app.buttons["profile.suggestion"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: patience))
        suggestion.tap()
        let save = app.buttons["profile.save"]
        wait(for: "isEnabled == true", on: save)
        save.tap()
        let another = app.buttons["duo.another"]
        XCTAssertTrue(another.waitForExistence(timeout: patience))
        another.tap()
        app.buttons["invite.share"].tap()
        let share = app.descendants(matching: .any)["Copy"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: patience))
        openDeadInvite(app)
        XCTAssertTrue(share.waitForNonExistence(timeout: patience), "the share sheet covers it")
        app.buttons["Dismiss"].firstMatch.tap()
        app.buttons["invite.text"].firstMatch.tap()
        tapInFront(app.staticTexts, "Anna Haro")
        tapInFront(app.staticTexts, "Kate Bell")
        tapInFront(app.buttons, "Done")
        let picks = app.buttons["picked.done"].firstMatch
        XCTAssertTrue(picks.waitForExistence(timeout: patience))
        openDeadInvite(app)
        XCTAssertTrue(picks.waitForNonExistence(timeout: patience), "your picks cover it")
        app.buttons["Dismiss"].firstMatch.tap()
        app.buttons["duo.code"].tap()
        XCTAssertTrue(app.textFields["pals.code"].firstMatch.waitForExistence(timeout: patience))
        openDeadInvite(app)
        XCTAssertTrue(app.textFields["pals.code"].firstMatch.waitForNonExistence(timeout: patience))
        proof("dead-invite-duo")
    }

    /// He comes on, says something, has something to say about being poked, and none of it sends.
    func testPokingYourPoo() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES"])
        let poo = app.descendants(matching: .any)["wheel.poo"].firstMatch, says = app.staticTexts["show.says"].firstMatch
        XCTAssertTrue(poo.waitForExistence(timeout: patience))
        XCTAssertTrue(says.waitForExistence(timeout: patience), "he never said a word")
        frames("show-entrance", count: 5)
        sleep(8)
        frames("show-visitor", count: 4)
        let ring = app.otherElements["wheel"].firstMatch, kind = ring.value as? String
        for _ in 0..<4 { poo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap() }
        XCTAssertTrue(says.waitForExistence(timeout: patience))
        frames("show-poked", count: 3)
        poo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).press(forDuration: 0.1, thenDragTo: poo.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.2)))
        frames("show-pulled", count: 2)
        XCTAssertEqual(ring.value as? String, kind, "poking him turned the wheel")
        XCTAssertFalse(app.buttons["celebration.done"].waitForExistence(timeout: 2), "poking him sent something")
        pressSend(in: app)
        frames("show-high-five", count: 6)
        XCTAssertTrue(app.buttons["celebration.done"].waitForExistence(timeout: patience))
    }

    /// The loo says when somebody you don't know is there, and nothing about it when they're all pals.
    /// However many are there, the big button and where things fly are in the same place.
    /// A reaction to an earlier poo waits in the feed. Nothing about it is in the loo, where it looked as if somebody was there.
    func testTheFeedSaysWhoReactedToWhichPoo() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzEarlier", "YES", "-PoopalzTab", "feed"])
        let line = app.buttons["feed.newlyReacted"]
        XCTAssertTrue(line.waitForExistence(timeout: patience))
        XCTAssertTrue(line.label.hasPrefix("Felix reacted to your ") && line.label.hasSuffix(" with 😂"), line.label)
        proof("feed-newly-reacted")
        line.tap()
        let about = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'feed.reaction' AND label == '😂 from Felix'")).firstMatch
        wait(for: "isHittable == true", on: about)
    }

    func testTheLooSaysWhenSomebodyIsAStranger() {
        var places: [CGRect]?
        for (many, stranger) in [(1, false), (3, false), (8, true)] {
            let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzCrowd", "\(many)"])
            pressSend(in: app)
            let here = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'play.here' AND label \(many == 1 ? "==" : "BEGINSWITH") 'Here: you\(many == 1 ? "" : ", ")'")).firstMatch
            XCTAssertTrue(here.waitForExistence(timeout: patience))
            let words = app.staticTexts["play.strangers"]
            // They all come in at once, so whoever it's about and the words are there together.
            if stranger {
                XCTAssertTrue(words.waitForExistence(timeout: 2))
                XCTAssertEqual(words.label, "Some names are hidden. Only your pals see your name.")
            } else {
                XCTAssertFalse(words.exists)
            }
            proof("loo-\(many)")
            let flush = app.buttons["celebration.done"]
            waitUntilStill(flush)
            let now = [flush.frame, app.buttons["play.area"].frame]
            XCTAssertEqual(now, places ?? now, "\(many) in the loo moved something")
            places = now
            flush.tap()
            XCTAssertTrue(flush.waitForNonExistence(timeout: patience))
        }
    }

    func testReportingAPal() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "pals"])
        let more = app.buttons["More for Felix"]
        XCTAssertTrue(more.waitForExistence(timeout: patience))
        if !more.isHittable { app.swipeUp() }
        more.tap()
        let report = app.buttons["Report"]
        XCTAssertTrue(report.waitForExistence(timeout: patience))
        proof("pals-more")
        app.buttons["Mute"].tap()
        XCTAssertTrue(app.staticTexts["@felixflushes · Best 🔥 12 · Muted"].waitForExistence(timeout: patience))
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
        // Who gets it and what it says are there before you tap.
        XCTAssertTrue(app.buttons["send.who"].label.hasPrefix("To all 3 pals"), app.buttons["send.who"].label)
        XCTAssertTrue(app.buttons["line.text"].isHittable)
        proof("wheel-first")
        pressSend(in: app)

        // The celebration, caught while the pals pop in for the high-five, then at rest.
        frames("celebration-pop", count: 5)
        let flush = app.buttons["celebration.done"]
        XCTAssertTrue(flush.waitForExistence(timeout: patience))
        proof("celebration")
        waitUntilStill(flush)
        flush.tap()

        // Whoever said "not now" is asked once more, after their first drop.
        XCTAssertTrue(app.staticTexts["push.question"].waitForExistence(timeout: patience))
        proof("first-drop-notifications")
        assertPushQuestionFits(app)
        // Nothing opens by itself, not even how it went.
        let bristol = app.buttons["bristol.4"]
        XCTAssertFalse(bristol.exists)
        skip.tap()
        XCTAssertTrue(app.staticTexts["push.question"].waitForNonExistence(timeout: patience))

        // How it went, for whoever taps the line under the wheel. It stays up until you say so.
        proof("how-was-it")
        let line = app.buttons["wheel.howWasIt"]
        line.tap()
        XCTAssertTrue(bristol.waitForExistence(timeout: patience))
        proof("how-did-it-go")
        app.buttons["notice.cramps"].tap()
        app.buttons["notice.strained"].tap()
        XCTAssertTrue(app.buttons["notice.strained"].isSelected)
        proof("details")
        bristol.tap()
        XCTAssertFalse(bristol.waitForNonExistence(timeout: 3), "a tap on a shape shouldn't close it")
        XCTAssertTrue(bristol.isSelected)
        proof("how-did-it-go-picked")
        app.buttons["details.done"].tap()
        XCTAssertTrue(bristol.waitForNonExistence(timeout: patience))
        XCTAssertFalse(line.exists, "it's been answered")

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

    /// You may have eaten since, so an older poo asks about its own day.
    func testAnOlderPooAsksAboutTheDayBefore() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedLog", "YES", "-PoopalzTab", "me"])
        let link = app.descendants(matching: .any)["me.log"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: patience))
        link.tap()
        // The newest was three hours ago.
        let row = app.buttons["log.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: patience))
        row.tap()
        let rushed = app.buttons["notice.rushed"]
        XCTAssertTrue(rushed.waitForExistence(timeout: patience))
        rushed.tap()
        for _ in 0..<4 where !app.textFields["ate.note"].firstMatch.isHittable { app.swipeUp() }
        XCTAssertTrue(app.staticTexts["What'd you have the day before?"].exists)
        app.buttons["ate.fizzy"].tap()
        proof("older-poo")
        app.buttons["details.done"].tap()
        XCTAssertTrue(rushed.waitForNonExistence(timeout: patience))
        XCTAssertTrue(row.label.contains("Had to rush") && row.label.contains("🥤"), row.label)
    }

    func testDeletingOnePoo() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES", "-PoopalzTab", "me"])
        let link = app.descendants(matching: .any)["me.log"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: patience))
        link.tap()
        let row = app.buttons["log.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: patience))
        let (newest, next) = (row.label, app.buttons.matching(identifier: "log.row").element(boundBy: 1).label)
        XCTAssertNotEqual(newest, next)
        row.tap()
        let delete = app.buttons["details.delete"]
        XCTAssertTrue(app.buttons["details.done"].waitForExistence(timeout: patience))
        for _ in 0..<5 where !delete.exists || !delete.isHittable { app.swipeUp() }
        proof("delete-one")
        delete.tap()
        let sure = app.buttons["Delete poo"].firstMatch
        XCTAssertTrue(sure.waitForExistence(timeout: patience))
        proof("delete-one-sure")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(sure.waitForNonExistence(timeout: patience))
        delete.tap()
        XCTAssertTrue(sure.waitForExistence(timeout: patience))
        sure.tap()
        XCTAssertTrue(app.buttons["details.done"].waitForNonExistence(timeout: patience))
        wait(for: "label == '\(next.replacingOccurrences(of: "'", with: "\\'"))'", on: row)
        proof("delete-one-gone")

        // One your pals got says that it goes from their feeds too.
        openTab("Drop", in: app)
        pressSend(in: app)
        XCTAssertTrue(app.buttons["celebration.done"].waitForExistence(timeout: patience))
        waitUntilStill(app.buttons["celebration.done"])
        app.buttons["celebration.done"].tap()
        XCTAssertTrue(app.buttons["celebration.done"].waitForNonExistence(timeout: patience))
        openTab("Me", in: app)
        if !row.waitForExistence(timeout: 3) { link.tap() }
        XCTAssertTrue(row.waitForExistence(timeout: patience))
        row.tap()
        XCTAssertTrue(app.buttons["details.done"].waitForExistence(timeout: patience))
        for _ in 0..<5 where !delete.exists || !delete.isHittable { app.swipeUp() }
        delete.tap()
        XCTAssertTrue(sure.waitForExistence(timeout: patience))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'pals'")).firstMatch.exists)
        proof("delete-one-sent")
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
                          "-PoopalzNow", Self.reviewDay, "-PoopalzHighFiveSeconds", "600"])
        // The wheel changes size as your pals arrive and what's under it gets shorter or taller.
        _ = sendInItsPlace(in: app)
        waitUntilStill(app.otherElements["wheel"].firstMatch)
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
        XCTAssertTrue(drop.label.hasPrefix("Send, with #"), drop.label)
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
        openReview(app, saving: "review")
        XCTAssertFalse(app.descendants(matching: .any)["review.share"].exists, "the map is only for you")
        app.buttons["review.close"].tap()
        wait(for: "isHittable == true", on: app.buttons["me.review"])
        app.swipeUp()
        proof("me-scrolled")
    }

    /// The review only shows around New Year, and for the first days of a month.
    private static let reviewDay = "2026-12-28T12:00:00Z"

    /// Opens the review from Me and swipes to its last page.
    private func openReview(_ app: XCUIApplication, saving name: String? = nil, pages: Int = 5) {
        let review = app.buttons["me.review"]
        XCTAssertTrue(review.waitForExistence(timeout: patience), "a review is due")
        review.tap()
        XCTAssertTrue(app.descendants(matching: .any)["review.share"].firstMatch.waitForExistence(timeout: patience))
        sleep(1)
        if let name { proof("\(name)-1") }
        for page in 2...pages {
            app.swipeLeft()
            sleep(1)
            if let name { proof("\(name)-\(page)") }
        }
    }

    /// The switch in Settings, iOS's own question, a poo on the map, and gone again.
    func testRememberWhere() {
        // Nowhere near the sample log's London and Paris.
        let (latitude, longitude) = (64.15, -21.94)
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: latitude, longitude: longitude))
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func openSettings(_ app: XCUIApplication) -> XCUIElement {
            openTab("Me", in: app)
            XCTAssertTrue(app.buttons["me.settings"].waitForExistence(timeout: patience))
            app.buttons["me.settings"].tap()
            let remember = app.switches["me.where"].firstMatch
            XCTAssertTrue(remember.waitForExistence(timeout: patience))
            for _ in 0..<4 where !remember.isHittable { app.swipeUp() }
            return remember
        }
        func turnOn(_ toggle: XCUIElement, in app: XCUIApplication, answering label: String, saving name: String) {
            let button = springboard.alerts.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
            flip(toggle, in: app, toBring: button, "iOS should ask")
            proof(name)
            button.tap()
        }
        let args = ["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES", "-PoopalzNow", Self.reviewDay]

        // No to iOS: the switch goes back off, and says why.
        XCUIApplication().resetAuthorizationStatus(for: .location)
        var app = launch(args)
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        var remember = openSettings(app)
        XCTAssertEqual(remember.value as? String, "0")
        proof("where-switch")
        turnOn(remember, in: app, answering: "Don", saving: "where-ios-asks")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Turn on Location'")).firstMatch.waitForExistence(timeout: patience))
        wait(for: "value == '0'", on: remember)
        sleep(1)
        proof("where-after-a-no")

        // Yes: the next poo's place is on the map.
        app.terminate()
        app.resetAuthorizationStatus(for: .location)
        app = launch(args)
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        remember = openSettings(app)
        turnOn(remember, in: app, answering: "Allow While", saving: "where-ios-asks-again")
        wait(for: "value == '1'", on: remember)
        openTab("Drop", in: app)
        pressSend(in: app)
        XCTAssertTrue(app.buttons["celebration.done"].waitForExistence(timeout: patience))
        waitUntilStill(app.buttons["celebration.done"])
        app.buttons["celebration.done"].tap()
        XCTAssertTrue(app.buttons["celebration.done"].waitForNonExistence(timeout: patience))
        openTab("Me", in: app)
        let back = app.buttons["bar.back"]
        if back.exists { back.tap() }
        openReview(app)
        // iOS only says roughly where, so it's near rather than exact.
        let spots = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'review.spot.'"))
        func isThere() -> Bool {
            spots.allElementsBoundByIndex.contains { spot in
                let place = spot.identifier.dropFirst("review.spot.".count).split(separator: ",").compactMap { Double($0) }
                return place.count == 2 && abs(place[0] - latitude) < 0.3 && abs(place[1] - longitude) < 0.6
            }
        }
        let end = Date(timeIntervalSinceNow: patience)
        while !isThere(), Date.now < end { sleep(1) }
        proof("where-map")
        let places = Set(spots.allElementsBoundByIndex.map { $0.identifier }).count
        XCTAssertEqual(places, 3, "London, Paris and here: two spots in London are one place")
        XCTAssertTrue(app.staticTexts["\(places) places"].exists, "the number should match the poos on the map")
        XCTAssertTrue(isThere(), "the poo's place wasn't kept")
        app.buttons["review.close"].tap()

        // Still there once the app has been closed and opened again (#318).
        app.terminate()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzNow", Self.reviewDay]
        app.launch()
        openTab("Me", in: app)
        openReview(app)
        XCTAssertTrue(spots.firstMatch.waitForExistence(timeout: patience), "the map went when the app closed")
        XCTAssertTrue(isThere(), "the poo's place went when the app closed")
        proof("where-map-after-reopening")
        app.buttons["review.close"].tap()

        // Forgotten, all of it: no map left to swipe to.
        wait(for: "isHittable == true", on: app.buttons["me.review"])
        remember = openSettings(app)
        let forget = app.buttons["Forget"].firstMatch
        flip(remember, in: app, toBring: forget, "Poopalz should ask before it forgets")
        proof("where-forget")
        forget.tap()
        wait(for: "value == '0'", on: remember)
        back.tap()
        openReview(app)
        XCTAssertTrue(app.descendants(matching: .any)["review.share"].firstMatch.exists, "the last page is one to share, not a map")
        XCTAssertEqual(spots.count, 0)
        proof("where-forgotten")
    }

    /// "Allow Once" runs out. The next poo finds that out, asks nothing, and leaves word on Me and in Settings.
    func testAllowOnceRunsOut() {
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 64.15, longitude: -21.94))
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let args = ["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES"]
        func openSettings(_ app: XCUIApplication, through button: String) -> XCUIElement {
            XCTAssertTrue(app.buttons[button].waitForExistence(timeout: patience))
            app.buttons[button].tap()
            let remember = app.switches["me.where"].firstMatch
            XCTAssertTrue(remember.waitForExistence(timeout: patience))
            for _ in 0..<4 where !remember.isHittable { app.swipeUp() }
            return remember
        }
        XCUIApplication().resetAuthorizationStatus(for: .location)
        var app = launch(args + ["-PoopalzTab", "me"])
        var remember = openSettings(app, through: "me.settings")
        let once = springboard.alerts.buttons["Allow Once"]
        flip(remember, in: app, toBring: once, "iOS should ask")
        once.tap()
        wait(for: "value == '1'", on: remember)

        // iOS forgets the answer. The reset makes sure it has by now. Opened again with everything still there.
        app.terminate()
        app.resetAuthorizationStatus(for: .location)
        app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES"] + args
        app.launch()
        pressSend(in: app)
        XCTAssertTrue(app.buttons["celebration.done"].waitForExistence(timeout: patience))
        waitUntilStill(app.buttons["celebration.done"])
        XCTAssertFalse(springboard.alerts.firstMatch.exists, "a poo is no time for iOS's question")
        app.buttons["celebration.done"].tap()
        XCTAssertTrue(app.buttons["celebration.done"].waitForNonExistence(timeout: patience))

        openTab("Me", in: app)
        XCTAssertTrue(app.buttons["me.whereStopped"].waitForExistence(timeout: patience), "Me should say it stopped")
        proof("where-stopped-me")
        remember = openSettings(app, through: "me.whereStopped")
        XCTAssertEqual(remember.value as? String, "0")
        XCTAssertTrue(app.staticTexts["me.whereWhy"].exists, "Settings should say why")
        proof("where-stopped-settings")
        app.buttons["bar.back"].tap()
        XCTAssertTrue(app.buttons["me.settings"].waitForExistence(timeout: patience))
        XCTAssertFalse(app.buttons["me.whereStopped"].exists, "once you know, Me stops saying it")
    }

    /// Pings that are off, or not getting through, are said on Me and in Settings, and turned on from there.
    func testPingsAreOff() {
        let args = ["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "me", "-PoopalzPings"]
        var app = launch(args + ["broken"])
        let row = { (id: String) in app.buttons[id].firstMatch }
        XCTAssertTrue(row("me.pings").waitForExistence(timeout: patience))
        XCTAssertTrue(row("me.pings").label.hasPrefix("Pings aren't getting through"), row("me.pings").label)
        proof("pings-broken")
        app.terminate()

        app = launch(args + ["never_asked"])
        XCTAssertTrue(row("me.pings").waitForExistence(timeout: patience))
        XCTAssertTrue(row("me.pings").label.hasPrefix("Pings are off"), row("me.pings").label)
        proof("pings-off-me")
        app.buttons["me.settings"].tap()
        XCTAssertTrue(row("settings.pings").waitForExistence(timeout: patience))
        proof("pings-off-settings")
        row("settings.pings").tap()
        XCTAssertTrue(row("settings.pings").waitForNonExistence(timeout: patience), "it should go once they're on")
        app.buttons["bar.back"].tap()
        XCTAssertTrue(app.buttons["me.settings"].waitForExistence(timeout: patience))
        XCTAssertFalse(row("me.pings").exists)
        app.terminate()

        app = launch(args + ["off"])
        XCTAssertTrue(row("me.pings").waitForExistence(timeout: patience))
        row("me.pings").tap()
        XCTAssertTrue(XCUIApplication(bundleIdentifier: "com.apple.Preferences").wait(for: .runningForeground, timeout: patience), "it should open the iPhone's Settings")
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
        // Waited for together: one after the other, first run spent the wheel's whole wait on every run, three minutes (#579).
        let firstScreen = opened.buttons.matching(NSPredicate(format: "identifier IN {'wheel.drop', 'onboarding.start'}")).firstMatch
        XCTAssertTrue(firstScreen.waitForExistence(timeout: patience), "the app should open on the wheel or first run after the launch screen")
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

        // Under your pals, so it can start off the screen.
        for _ in 0..<4 where !app.buttons["pals.myCode"].firstMatch.isHittable { app.swipeUp(velocity: .slow) }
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

        // Kate is already here, by one of her numbers; Anna isn't.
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
        let lee = app.buttons["Add Lee"].firstMatch, findable = app.switches["findable"].firstMatch
        XCTAssertTrue(lee.exists, "Lee is Felix's pal, so you might know him")
        for _ in 0..<4 where !findable.isHittable { app.swipeUp() }
        XCTAssertTrue(findable.isHittable, "\"Let pals find me\" can't be reached")
        XCTAssertGreaterThanOrEqual(findable.frame.minY, lee.frame.maxY, "people you might know come before \"Let pals find me\"")
        proof("pals-findable")
    }

    /// Signing up left pals finding you on, but both tries failed. It still shows on, and you can turn it off (#534).
    func testFindingYouStaysOnWhenSignUpCouldNotTurnItOn() {
        let app = launch(["-PoopalzFindableFails", "2"])
        signIn(app)
        pickHandle(app)
        let solo = app.buttons["duo.solo"]
        XCTAssertTrue(solo.waitForExistence(timeout: patience))
        solo.tap()
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        openTab("Pals", in: app)
        let findable = app.switches["findable"].firstMatch
        for _ in 0..<6 where !findable.isHittable { app.swipeUp() }
        XCTAssertTrue(findable.isHittable, "\"Let pals find me\" can't be reached")
        XCTAssertEqual(findable.value as? String, "1", "it says off, after you left it on")
        proof("pals-findable-after-sign-up")
        // Held, as `flip` does: iOS's switch often ignores a short touch.
        waitUntilStill(findable)
        findable.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).press(forDuration: 0.2)
        wait(for: "value == '0'", on: findable)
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
        let another = app.buttons["duo.another"]
        for _ in 0..<4 where !another.isHittable { app.swipeUp() }
        another.tap()
        for _ in 0..<4 where !app.buttons["duo.code"].isHittable { app.swipeUp() }
        proof("onboarding-invites-out-end")
        app.buttons["duo.code"].tap()
        let code = app.textFields["pals.code"].firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: patience))
        code.tap()
        type("nina4242", into: code)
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
        app.swipeUp()
        proof("onboarding-invited-by-email-end")
        app.swipeDown()
        accept.tap()
        XCTAssertTrue(app.buttons["onboarding.notify"].waitForExistence(timeout: patience))
        XCTAssertEqual(app.staticTexts["duo.title"].label, "You and Dana are a duo!")
    }

    /// Invited before having the app: the invite page left the link on the clipboard, and first run says who it's from.
    func testAnInviteSurvivesTheInstall() {
        UIPasteboard.general.string = "https://poopalz.com/p/nina4242"
        let app = launch()
        let paste = app.buttons["onboarding.paste"].firstMatch
        XCTAssertTrue(paste.waitForExistence(timeout: patience))
        proof("onboarding-paste")
        paste.tap()
        XCTAssertTrue(app.staticTexts["Nina (@nina) wants to be your pal. You'll each know when the other one goes."].waitForExistence(timeout: patience))
        proof("onboarding-invited")
    }

    /// Send and who gets it are on screen however big the words are. What it says is a scroll away.
    func testSendIsInReachAtTheLargestText() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES",
                          "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        sleep(1)
        proof("wheel-largest-text")
        XCTAssertTrue(app.buttons["wheel.drop"].isHittable)
        XCTAssertTrue(app.buttons["send.who"].isHittable)
        // The ring turns under a finger, as ever. From him, the page scrolls.
        let place = app.buttons["send.who"].frame.minY, him = app.descendants(matching: .any)["wheel.poo"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        him.press(forDuration: 0.05, thenDragTo: him.withOffset(CGVector(dx: 0, dy: -200)))
        waitUntilStill(app.buttons["send.who"])
        XCTAssertLessThan(app.buttons["send.who"].frame.minY, place - 50, "a swipe that starts on him doesn't scroll the page")
        for id in ["line.text", "wheel.brewing"] {
            for _ in 0..<4 where !app.buttons[id].isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(app.buttons[id].isHittable, "\(id) can't be reached")
        }
        proof("wheel-largest-text-scrolled")
    }

    /// "change" picks a few, the wheel says who, and they're the ones told. The next one starts at everybody again.
    func testPickingAFew() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES"])
        let who = app.buttons["send.who"]
        XCTAssertTrue(who.waitForExistence(timeout: patience))
        who.tap()
        let pals = app.buttons.matching(identifier: "picker.pal")
        XCTAssertTrue(pals.firstMatch.waitForExistence(timeout: patience))
        XCTAssertTrue(app.buttons["picker.all"].isSelected)
        pals.element(boundBy: 0).tap()
        pals.element(boundBy: 1).tap()
        XCTAssertFalse(app.buttons["picker.all"].isSelected)
        proof("few-picker")
        app.buttons["picker.close"].tap()
        XCTAssertTrue(pals.firstMatch.waitForNonExistence(timeout: patience))
        XCTAssertFalse(app.buttons["celebration.done"].exists, "picking shouldn't send")
        XCTAssertTrue(who.label.hasPrefix("To Felix and Maya"), who.label)
        XCTAssertEqual(app.buttons["wheel.brewing"].value as? String, "Sends Felix and Maya a poo warning instead, right away")
        proof("few-wheel")
        // Two fast taps are one poo.
        sendInItsPlace(in: app).doubleTap()
        let told = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Sent to 2 pals.'")).firstMatch
        XCTAssertTrue(told.waitForExistence(timeout: patience))
        let canTap = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: app.buttons["celebration.done"])
        XCTAssertEqual(XCTWaiter.wait(for: [canTap], timeout: patience), .completed)
        proof("few-sent")
        app.buttons["celebration.done"].tap()
        XCTAssertTrue(app.buttons["celebration.done"].waitForNonExistence(timeout: patience))
        XCTAssertTrue(who.label.hasPrefix("To all 3 pals"), who.label)
        openTab("Me", in: app)
        let count = app.otherElements["me.count"].firstMatch
        XCTAssertTrue(count.waitForExistence(timeout: patience))
        XCTAssertTrue(count.label.contains("Poo Count: 1"), count.label)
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
        waitUntilStill(app.buttons["react.any"])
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
            waitUntilStill(opener)
            opener.tap()
            let any = app.buttons["react.any"]
            XCTAssertTrue(any.waitForExistence(timeout: patience))
            // Asking whether it can be tapped fails the test while the ring springs open (#335). So does asking where it is just as
            // the words above the ring change, so the taps below go by where it came to rest.
            let place = waitUntilStill(any)
            let corner = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: place.minX, dy: place.minY))
            // Beside +, on the ring: the ring stays, so the next tap still finds it.
            corner.withOffset(CGVector(dx: 62, dy: 25)).tap()
            // Its corner is it too. XCTest sometimes picks that by itself (#228), and so can a finger.
            corner.withOffset(CGVector(dx: 5, dy: 5)).tap()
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
        pressSend(in: app)
        pick(app.buttons["play.react"], "loo")
        frames("any-emoji-loo", count: 4)
    }

    /// VoiceOver found the loo behind the open ring.
    func testVoiceOverStaysWithTheRing() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES"])
        pressSend(in: app)
        let loo = app.buttons["play.area"]
        XCTAssertTrue(loo.waitForExistence(timeout: patience))
        waitUntilStill(app.buttons["play.react"])
        app.buttons["play.react"].tap()
        XCTAssertTrue(app.buttons["react.any"].waitForExistence(timeout: patience))
        XCTAssertTrue(loo.waitForNonExistence(timeout: 5), "with the ring up, the loo should be out of the way")
        app.buttons["play.react"].tap()
        XCTAssertTrue(loo.waitForExistence(timeout: patience), "and back once the ring closes")
    }

    /// Every reaction says who sent it, however many there are, and yours says you.
    func testReactionsSayWho() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "feed", "-PoopalzReactions", "YES", "-PoopalzPicture", "YES"])
        func pill(_ label: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'feed.reaction' AND label == %@", label)).firstMatch
        }
        XCTAssertTrue(pill("🙌 from Felix, Bartholomew Featherstone, Maya, and Dana").waitForExistence(timeout: patience))
        XCTAssertTrue(pill("😂 from Oren").exists)
        XCTAssertTrue(pill("A picture from Felix").exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'dropped an explosive one'")).firstMatch.exists)
        // The top one is yours: it shows what pals reacted with, and only theirs under it can be reacted to.
        let names = app.staticTexts.matching(identifier: "feed.name")
        XCTAssertEqual(names.element(boundBy: 0).label.lowercased(), "you")
        let react = app.buttons["feed.react"].firstMatch
        XCTAssertGreaterThan(react.frame.minY, pill("😂 from Oren").frame.maxY, "your own poo has a reaction button")
        proof("who-reacted")
        react.tap()
        let joy = app.buttons["react.Tears of joy"]
        XCTAssertTrue(joy.waitForExistence(timeout: patience))
        waitUntilStill(joy)
        wait(for: "isHittable == true", on: joy)
        joy.tap()
        XCTAssertTrue(pill("😂 from You and Theo").waitForExistence(timeout: patience))
        XCTAssertTrue(joy.waitForNonExistence(timeout: patience))
        proof("who-reacted-you")
    }

    /// A picture a pal made shows on the drop, and flies about in the loo.
    func testPictures() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "feed", "-PoopalzPicture", "YES", "-PoopalzCrowd", "5"])
        let picture = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'feed.reaction' AND label BEGINSWITH 'A picture'")).firstMatch
        XCTAssertTrue(picture.waitForExistence(timeout: patience))
        proof("picture-feed")
        openTab("Drop", in: app)
        pressSend(in: app)
        XCTAssertTrue(app.buttons["play.react"].waitForExistence(timeout: patience))
        frames("picture-loo", count: 6)
    }

    /// With nobody to tell, the thing to do is get somebody.
    func testDroppedWithNoPalsOffersAnInvite() {
        let app = launch(["-PoopalzSkipOnboarding", "YES"])
        XCTAssertTrue(app.staticTexts["No pals yet. It still goes in your log."].waitForExistence(timeout: patience))
        XCTAssertEqual(app.buttons["wheel.drop"].label, "Log it, with #good'ol")
        XCTAssertEqual(app.buttons["wheel.brewing"].value as? String, "Goes in your log right away. Nobody is told.")
        proof("no-pals")
        pressSend(in: app)
        XCTAssertTrue(app.buttons["celebration.invite"].waitForExistence(timeout: patience))
        proof("dropped-alone")
    }

    /// Felix shows you how his went, and you show him yours.
    func testTheInnerBowl() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzBowl", "YES"])
        pressSend(in: app)
        XCTAssertTrue(app.buttons["celebration.done"].waitForExistence(timeout: patience))
        waitUntilStill(app.buttons["celebration.done"])
        app.buttons["celebration.done"].tap()
        // The line is there behind the loo, which takes the tap until it's gone.
        XCTAssertTrue(app.buttons["celebration.done"].waitForNonExistence(timeout: patience))
        let line = app.buttons["wheel.howWasIt"]
        XCTAssertTrue(line.waitForExistence(timeout: patience))
        line.tap()
        XCTAssertTrue(app.buttons["notice.bloating"].waitForExistence(timeout: patience))
        app.buttons["notice.bloating"].tap()
        // Half open, only the tops of the foods show, so the whole page comes up first.
        let pick = app.buttons["bowl.pick"]
        for _ in 0..<4 where !pick.isHittable { app.swipeUp() }
        let spicy = app.buttons["ate.spicy"]
        spicy.tap()
        XCTAssertTrue(spicy.isSelected)
        XCTAssertTrue(app.staticTexts["What've you had since yesterday?"].exists)
        proof("bowl-details")
        pick.tap()
        let felix = app.buttons.matching(identifier: "bowl.pal").element(boundBy: 0)
        XCTAssertTrue(felix.waitForExistence(timeout: patience))
        XCTAssertTrue(app.descendants(matching: .any)["bowl.cantOpen"].waitForExistence(timeout: patience))
        XCTAssertEqual(app.buttons.matching(identifier: "bowl.pal").count, 2)
        felix.tap()
        proof("bowl-picker")
        app.buttons["bowl.done"].tap()
        XCTAssertTrue(app.buttons["bowl.shown"].waitForExistence(timeout: patience))
        proof("bowl-shown")
        // Taken back, and Felix is one tap away the next time.
        app.buttons["bowl.back"].tap()
        let again = app.buttons["bowl.show"]
        XCTAssertTrue(again.waitForExistence(timeout: patience))
        XCTAssertTrue(again.label.contains("Felix"), again.label)
        proof("bowl-again")
        again.tap()
        XCTAssertTrue(app.buttons["bowl.shown"].waitForExistence(timeout: patience))
        app.buttons["details.done"].tap()
        XCTAssertTrue(app.buttons["details.done"].waitForNonExistence(timeout: patience))
        app.tabBars.buttons["Feed"].tap()
        let his = app.descendants(matching: .any)["feed.shown"]
        XCTAssertTrue(his.waitForExistence(timeout: patience))
        XCTAssertTrue(his.label.contains("Type 6"))
        proof("bowl-feed")
    }

    /// One picture for your own log: chosen, blurred until you tap it, and gone when you say so.
    func testAPrivatePicture() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzBowl", "YES"])
        pressSend(in: app)
        XCTAssertTrue(app.buttons["celebration.done"].waitForExistence(timeout: patience))
        waitUntilStill(app.buttons["celebration.done"])
        app.buttons["celebration.done"].tap()
        XCTAssertTrue(app.buttons["celebration.done"].waitForNonExistence(timeout: patience))
        let line = app.buttons["wheel.howWasIt"]
        XCTAssertTrue(line.waitForExistence(timeout: patience))
        line.tap()
        XCTAssertTrue(app.buttons["notice.bloating"].waitForExistence(timeout: patience))
        proof("picture-details-top")
        let add = app.buttons["picture.add"]
        for _ in 0..<5 where !add.isHittable { app.swipeUp() }
        proof("picture-add")
        add.tap()
        let choose = app.buttons["Choose one"]
        XCTAssertTrue(choose.waitForExistence(timeout: patience))
        choose.tap()
        // Apple's picker, with the simulator's own pictures.
        let photo = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: patience))
        // The picker is another app's page, so XCUITest can't say when a picture there takes taps.
        sleep(2)
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let kept = app.buttons["picture.kept"]
        XCTAssertTrue(kept.waitForExistence(timeout: patience))
        XCTAssertEqual(kept.label, "Your picture, hidden")
        for _ in 0..<3 where !app.buttons["picture.delete"].isHittable { app.swipeUp() }
        proof("picture-hidden")
        kept.tap()
        wait(for: "label == 'Your picture'", on: kept)
        proof("picture-shown")
        for _ in 0..<3 where !app.buttons["picture.delete"].isHittable { app.swipeUp() }
        // It may be the only copy, so it asks first.
        app.buttons["picture.delete"].tap()
        let sure = app.buttons["Delete picture"].firstMatch
        XCTAssertTrue(sure.waitForExistence(timeout: patience))
        proof("picture-delete")
        XCTAssertFalse(app.buttons["details.done"].isHittable, "The question should cover the whole page")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(sure.waitForNonExistence(timeout: patience))
        XCTAssertTrue(kept.exists, "Cancel deleted the picture")
        app.buttons["picture.delete"].tap()
        XCTAssertTrue(sure.waitForExistence(timeout: patience))
        sure.tap()
        XCTAssertTrue(add.waitForExistence(timeout: patience))
        XCTAssertFalse(kept.exists)
    }

    func testDrawYourOwnFitsAtLargeText() {
        for size in ["L", "AccessibilityL", "AccessibilityXXXL"] {
            let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzCrowd", "5", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategory\(size)"])
            pressSend(in: app)
            XCTAssertTrue(app.buttons["play.react"].waitForExistence(timeout: patience))
            waitUntilStill(app.buttons["play.react"])
            app.buttons["play.react"].tap()
            XCTAssertTrue(app.buttons["react.draw"].waitForExistence(timeout: patience))
            app.buttons["react.draw"].tap()
            let title = app.staticTexts["draw.title"]
            XCTAssertTrue(title.waitForExistence(timeout: patience))
            proof("draw-title-\(size)")
            let close = app.buttons["draw.close"].frame
            XCTAssertFalse(title.frame.intersects(close), "\(size): the title \(title.frame) runs under Close \(close)")
            for id in ["draw.undo", "draw.done"] { XCTAssertLessThan(app.buttons[id].frame.height, 80, "\(size): \(id) is on more than one line") }
            app.terminate()
        }
    }

    /// Drawn while you're sat there, thrown about, and what your poo looks like in the feed.
    func testDrawYourOwn() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzCrowd", "5"])
        pressSend(in: app)
        XCTAssertTrue(app.buttons["play.react"].waitForExistence(timeout: patience))
        waitUntilStill(app.buttons["play.react"])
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
        // A slow simulator finishes a line seconds after the finger lifts. Nobody undoes or closes before they see it.
        wait(for: "value == '4 lines'", on: paper)
        app.buttons["draw.undo"].tap()
        wait(for: "value == '3 lines'", on: paper)
        XCTAssertTrue(app.buttons["draw.done"].isEnabled)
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
        XCTAssertTrue(app.buttons["celebration.done"].waitForNonExistence(timeout: patience))
        let badges = app.descendants(matching: .any)["details.badges"].firstMatch
        XCTAssertFalse(badges.waitForExistence(timeout: 2), "a new badge doesn't open anything either")
        app.buttons["wheel.howWasIt"].tap()
        XCTAssertTrue(badges.waitForExistence(timeout: patience))
        XCTAssertTrue(badges.label.contains("Poocasso"), badges.label)
        proof("badge-new")
        app.buttons["details.done"].tap()
        XCTAssertTrue(app.buttons["details.done"].waitForNonExistence(timeout: patience))
        XCTAssertTrue(app.buttons["wheel.howWasIt"].waitForNonExistence(timeout: patience), "closed empty, so it isn't asked again")
        app.tabBars.buttons["Me"].tap()
        let badge = app.descendants(matching: .any)["badge.poocasso"].firstMatch
        for _ in 0..<6 where !badge.isHittable { app.swipeUp() }
        XCTAssertEqual(badge.label, "Poocasso, You drew something while you went.")
        XCTAssertFalse(app.descendants(matching: .any)["badge.regulars"].exists, "only what you've earned")
        proof("badges")
    }

    func testSomethingsBrewing() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES"])
        XCTAssertTrue(app.buttons["wheel.brewing"].waitForExistence(timeout: patience))
        XCTAssertEqual(app.buttons["wheel.brewing"].value as? String, "Sends all 3 pals a poo warning instead, right away")
        proof("brewing-button")
        app.buttons["wheel.brewing"].tap()
        let landed = app.buttons["brewing.landed"]
        XCTAssertTrue(landed.waitForExistence(timeout: patience))
        proof("brewing-waiting")
        waitUntilStill(landed)
        let place = landed.frame
        landed.tap()
        let its = app.buttons["meToo.drop"]
        XCTAssertTrue(its.waitForExistence(timeout: patience))
        XCTAssertFalse(its.isEnabled, "one stray tap would send it")
        // Off the very middle, where it used to turn the wheel to whatever was nearest.
        its.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.6)).tap()
        sleep(1)
        XCTAssertEqual(its.label, "Pick one", "a tap on the middle picked something")
        proof("brewing-what-is-it")
        // It opens on #good'ol, so #beer is almost straight across.
        app.descendants(matching: .any)["meToo"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.41, dy: 0.88)).tap()
        wait(for: "label == 'That\\'s it, with #beer'", on: its)
        proof("brewing-its-beer")
        its.tap()
        wait(for: "label == 'Flush 🚽'", on: app.buttons["celebration.done"])
        XCTAssertFalse(landed.exists)
        XCTAssertEqual(app.buttons["celebration.done"].frame, place, "Flush isn't where It's happening! was")
        proof("brewing-landed")
    }

    /// Another phone of yours says what it was, or that it was nothing. This one keeps up, and lets you go.
    func testAnotherPhoneOfYoursSaysWhatItWas() {
        for (what, title, button) in [("lands", "It landed! 🍕", "Flush 🚽"), ("falseAlarm", "False alarm! 🚨", "Done")] {
            let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzElsewhere", what])
            XCTAssertTrue(app.buttons["wheel.brewing"].waitForExistence(timeout: patience))
            app.buttons["wheel.brewing"].tap()
            let done = app.buttons["celebration.done"]
            wait(for: "label == '\(button)' AND isEnabled == true", on: done)
            // "It landed!" makes way for who's here after a few seconds.
            XCTAssertTrue([title, "Just you and your poo"].contains(app.descendants(matching: .any)["celebration.title"].firstMatch.label))
            XCTAssertFalse(app.buttons["brewing.landed"].exists)
            proof("brewing-elsewhere-\(what)")
            // It ignores a tap for a second after it changes.
            Thread.sleep(forTimeInterval: 1.5)
            done.tap()
            XCTAssertTrue(done.waitForNonExistence(timeout: patience), "stuck in the loo")
        }
    }

    /// The line your pals get is there before you send. Leave it, roll another, or write your own.
    func testYourOwnWords() {
        let app = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES"])
        func open() {
            openTab("Drop", in: app)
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
        wait(for: "label == 'Avada cadabra'", on: app.buttons["line.text"])
        pressSend(in: app)
        let flush = app.buttons["celebration.done"]
        XCTAssertTrue(flush.waitForExistence(timeout: patience))
        waitUntilStill(flush)
        flush.tap()
        XCTAssertTrue(flush.waitForNonExistence(timeout: patience))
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
