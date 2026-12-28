import OuroFeel
import XCTest

/// Ouro Feel on every main screen, on every pull request that changes the app, so before every TestFlight build. Each
/// test runs one check on every screen; to add a screen, add it to `screens`.
@MainActor
final class FeelUITests: XCTestCase {
    /// What `-PoopalzTab` opens, and what shows once it has.
    private static let screens = [("wheel", "wheel.drop"), ("dropped", "celebration.done"), ("feed", "feed.react"), ("pals", "pals.addButton"), ("me", "me.count"), ("settings", "me.telemetry")]

    private func onEveryScreen(except skipped: Set<String> = [], picture: Bool = false, _ check: (OuroFeel) -> Void) {
        continueAfterFailure = true
        for (tab, landmark) in Self.screens where !skipped.contains(tab) {
            XCTContext.runActivity(named: tab) { _ in
                let app = XCUIApplication()
                app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES",
                                       "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES", "-PoopalzTab", ["dropped": "wheel", "settings": "me"][tab] ?? tab]
                app.launch()
                // The loo, which covers the wheel once you've dropped.
                if tab == "dropped" {
                    XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience), "the wheel didn't open")
                    app.buttons["wheel.drop"].tap()
                }
                if tab == "settings" {
                    XCTAssertTrue(app.buttons["me.settings"].waitForExistence(timeout: patience), "Me didn't open")
                    // Two seconds or so. A page that rebuilt itself without end took 15 to 278, then opened, and passed (#289).
                    // A slow Mac once took 10.6 (#304), so the limit is where that freeze begins.
                    let tapped = Date()
                    app.buttons["me.settings"].tap()
                    XCTAssertTrue(app.descendants(matching: .any)[landmark].firstMatch.waitForExistence(timeout: patience), "Settings didn't open")
                    XCTAssertLessThan(Date().timeIntervalSince(tapped), 15, "Settings froze as it opened")
                }
                XCTAssertTrue(app.descendants(matching: .any)[landmark].firstMatch.waitForExistence(timeout: patience), "\(tab) didn't open")
                // By name alone: on the iPhone Duo's cover the tabs are plain buttons, with no tab bar around them.
                XCTAssertTrue(app.buttons["Me"].firstMatch.waitForExistence(timeout: 10), "\(tab) has no tabs")
                if picture {
                    let shot = XCTAttachment(screenshot: app.screenshot())
                    shot.name = "phone-\(tab)"
                    shot.lifetime = .keepAlways
                    add(shot)
                }
                check(OuroFeel(app))
            }
        }
    }

    func testEverythingSitsInsideTheWindow() { onEveryScreen { $0.expect($0.insideWindow(poses: [.portrait])) } }
    /// Not the wheel or the loo: a drag turns one, and throws a poo in the other, which makes your face hop. That's what
    /// they're for. Their width is `insideWindow`'s to judge.
    func testNothingPansSideways() { onEveryScreen(except: ["wheel", "dropped"]) { $0.expect($0.viewportHolds(poses: [.portrait])) } }
    /// Nothing sits under the clock, the tabs or a floating button (Ari's phone, 2026-12-22), and words are whole, keep a
    /// margin from the sides and are meant for people. An iPhone Duo starts shut, so feel-duo.yml runs this on its
    /// cover; the Duo tour looks at the cover again after folding.
    func testEveryScreenReadsWell() { onEveryScreen(picture: true) { $0.expect($0.look()) } }
    /// The same for sheets at full height, which reach up beside a shut iPhone Duo's clock (anyhoo#1444): one that opens
    /// there and one pulled up to it.
    func testFullHeightSheetsReadWell() {
        continueAfterFailure = true
        func open(_ arguments: [String]) -> XCUIApplication {
            let app = XCUIApplication()
            app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES"] + arguments
            app.launch()
            return app
        }
        func look(_ app: XCUIApplication, at landmark: XCUIElement, _ name: String) {
            guard landmark.waitForExistence(timeout: patience) else { return XCTFail("\(name) didn't open") }
            sleep(1)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "sheet-\(name)"
            shot.lifetime = .keepAlways
            add(shot)
            let feel = OuroFeel(app)
            feel.expect(feel.look())
        }
        func tap(_ app: XCUIApplication, _ id: String) {
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: patience), "no \(id)")
            app.buttons[id].tap()
        }
        var app = open(["-PoopalzCrowd", "5"])
        tap(app, "wheel.drop")
        tap(app, "play.react")
        tap(app, "react.draw")
        look(app, at: app.descendants(matching: .any)["draw.paper"], "drawing")

        app = open(["-PoopalzTab", "me"])
        let sources = app.buttons["me.sources"]
        XCTAssertTrue(sources.waitForExistence(timeout: patience), "Me didn't open")
        for _ in 0..<6 where !sources.isHittable { app.swipeUp() }
        sources.tap()
        let title = app.staticTexts["Where our health facts come from"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: patience), "the sources didn't open")
        let half = title.frame.minY
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.02)))
        sleep(1)
        XCTAssertLessThan(title.frame.minY, half - 100, "the sources weren't pulled up")
        look(app, at: title, "sources")
    }
    /// The same before you're signed in, up to a sign-in that fails: an error is where a program's own words get out.
    func testFirstRunReadsWell() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzOffline", "YES"]
        app.launch()
        let feel = OuroFeel(app)
        func look(at landmark: String) {
            XCTAssertTrue(app.descendants(matching: .any)[landmark].firstMatch.waitForExistence(timeout: patience), "\(landmark) didn't show")
            sleep(1)
            continueAfterFailure = true
            feel.expect(feel.look())
            continueAfterFailure = false
        }
        look(at: "onboarding.start")
        app.buttons["onboarding.start"].tap()
        look(at: "signin.contact")
        app.textFields["signin.contact"].firstMatch.tap()
        type("ari@example.com", into: app.textFields["signin.contact"].firstMatch)
        app.buttons["signin.send"].tap()
        look(at: "signin.failure")
    }
    func testEveryTargetIsBigEnough() { onEveryScreen { $0.expect($0.targetsBigEnough(poses: [.portrait])) } }
    /// The clock and battery stand out from the brown while a page scrolls (Ari's phone, 2026-12-24).
    func testTheClockStaysReadable() { onEveryScreen(except: ["wheel"]) { $0.expect($0.clockStaysReadable()) } }
    /// Ari never wants a popup: nothing opens over the first screen, before signing up or with pals.
    func testNothingOpensUnasked() {
        for signedUp in [[], ["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES"]] {
            let app = XCUIApplication()
            app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES"] + signedUp
            app.launch()
            let feel = OuroFeel(app)
            feel.expect(feel.nothingOpensUnasked())
        }
    }
    /// The app, filming itself, once `button` is there to tap.
    private func filmed(_ tab: String, _ button: String) -> (XCUIApplication, XCUIElement) {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", tab]
        app.launchEnvironment = OuroFeel.injectedRecorderEnvironment ?? [:]
        app.launch()
        let button = app.buttons[button].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: patience), "\(tab) didn't open")
        return (app, button)
    }
    /// Your pals' newest, under the wheel on a shut iPhone Duo, stays put as you send, until the loo covers it. A line that
    /// was there for a moment once pushed it down (#285).
    func testNothingJumpsAsYouSend() throws {
        // Three sends, as a busy simulator doesn't always draw the frame it jumps in.
        var seen = 0
        for _ in 1...3 {
            let (app, drop) = filmed("wheel", "wheel.drop")
            try XCTSkipUnless(app.descendants(matching: .any)["cover.newest"].firstMatch.waitForExistence(timeout: 5), "Only a shut iPhone Duo shows it")
            let film = OuroFeel(app).recordedFilm(["cover.newest", "celebration.done"]) {
                drop.tap()
                XCTAssertTrue(app.descendants(matching: .any)["celebration.done"].firstMatch.waitForExistence(timeout: patience), "Nothing was sent")
            }
            let places = film.track("cover.newest").map(\.frame.minY)
            XCTAssertLessThanOrEqual((places.max() ?? 0) - (places.min() ?? 0), 1, "It jumped as you sent")
            // It was watched all the way to the loo, with no wait long enough to hide a jump.
            let times = film.frames.map(\.t)
            if places.count > 1, let loo = film.track("celebration.done").first?.t,
               !zip(times, times.dropFirst()).contains(where: { $1 <= loo && $1 - $0 > 0.3 }) { seen += 1 }
        }
        XCTAssertGreaterThan(seen, 0, "Could not check: no film showed the whole send")
    }
    /// Changing your mind halfway never makes anything jump: the reactions put away as they fan out go back
    /// from where they are, and a loo flushed as it slides in still slides in.
    func testMovementsCarryOn() {
        continueAfterFailure = true
        for (tab, thing, control, start) in [("feed", "react.Raised hands", "Close reactions", "feed.react"),
                                             ("wheel", "celebration.done", "celebration.done", "wheel.drop")] {
            let (app, button) = filmed(tab, start)
            let feel = OuroFeel(app)
            feel.expect(feel.keepsMoving(thing, whenPressing: control) {
                // Filmed again: the last loo leaves some time after it is flushed.
                _ = app.descendants(matching: .any)[thing].firstMatch.waitForNonExistence(timeout: patience)
                button.tap()
            })
        }
    }
    /// Watches once the app has finished fading in from launch, which a slow simulator can stretch (CI run 51278071219). A
    /// screen that never settles is watched all the same, and fails.
    func testNothingMovesAtRest() {
        onEveryScreen { feel in
            var tries = 0
            while tries < 5, !feel.stillWhileIdle(for: 1, poses: [.portrait]).passed { tries += 1 }
            feel.expect(feel.stillWhileIdle(poses: [.portrait]))
        }
    }
}
