import OuroFeel
import XCTest

/// Ouro Feel on every main screen, on every pull request, so before every TestFlight build. Each test runs one check on
/// every screen; to add a screen, add it to `screens`.
@MainActor
final class FeelUITests: XCTestCase {
    /// What `-PoopalzTab` opens, and what shows once it has.
    private static let screens = [("wheel", "wheel.drop"), ("dropped", "celebration.done"), ("feed", "feed.react"), ("pals", "pals.addButton"), ("me", "me.count"), ("settings", "me.telemetry")]

    private func onEveryScreen(except skipped: String? = nil, picture: Bool = false, _ check: (OuroFeel) -> Void) {
        continueAfterFailure = true
        for (tab, landmark) in Self.screens where tab != skipped {
            XCTContext.runActivity(named: tab) { _ in
                let app = XCUIApplication()
                app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES",
                                       "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES", "-PoopalzTab", ["dropped": "wheel", "settings": "me"][tab] ?? tab]
                app.launch()
                // The loo, which covers the wheel once you've dropped.
                if tab == "dropped" {
                    XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience), "the wheel didn't open")
                    app.buttons["wheel.drop"].tap()
                    XCTAssertTrue(app.buttons["picker.send"].waitForExistence(timeout: patience), "the picker didn't open")
                    app.buttons["picker.send"].tap()
                }
                if tab == "settings" {
                    XCTAssertTrue(app.buttons["me.settings"].waitForExistence(timeout: patience), "Me didn't open")
                    app.buttons["me.settings"].tap()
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
    /// Not the wheel: a drag across it turns it, which is what it is for. Its width is `insideWindow`'s to judge.
    func testNothingPansSideways() { onEveryScreen(except: "wheel") { $0.expect($0.viewportHolds(poses: [.portrait])) } }
    /// Nothing sits under the clock, the tabs or a floating button (Ari's phone, 2026-12-22), and words are whole, keep a
    /// margin from the sides and are meant for people. An iPhone Duo starts shut, so feel-duo.yml runs this on its
    /// cover; the Duo tour looks at the cover again after folding.
    func testEveryScreenReadsWell() { onEveryScreen(picture: true) { $0.expect($0.look()) } }
    func testTheHiddenCloseWorks() {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzCrowd", "5"]
        app.launch()
        /// Where a finger would land, whatever XCTest thinks of the button.
        func press(_ id: String) {
            let button = app.buttons[id], window = app.windows.firstMatch
            print("PROBE \(id) frame \(button.frame) hittable \(button.isHittable) window \(window.frame)")
            window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: button.frame.midX, dy: button.frame.midY)).tap()
        }
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience)); app.buttons["wheel.drop"].tap()
        let send = app.buttons["picker.send"], paper = app.descendants(matching: .any)["draw.paper"]
        XCTAssertTrue(send.waitForExistence(timeout: patience)); sleep(2)
        press("picker.close")
        let pickerClosed = send.waitForNonExistence(timeout: 8)
        print("PROBE picker X closed it: \(pickerClosed)")
        XCTAssertTrue(pickerClosed, "the picker's X took no tap")
        if pickerClosed { app.buttons["wheel.drop"].tap(); XCTAssertTrue(send.waitForExistence(timeout: patience)) }
        send.tap()
        for id in ["play.react", "react.draw"] { XCTAssertTrue(app.buttons[id].waitForExistence(timeout: patience), "no \(id)"); app.buttons[id].tap() }
        XCTAssertTrue(paper.waitForExistence(timeout: patience)); sleep(2)
        press("draw.close")
        let drawingClosed = paper.waitForNonExistence(timeout: 8)
        print("PROBE drawing X closed it: \(drawingClosed)")
        XCTAssertTrue(drawingClosed, "the drawing sheet's X took no tap")
        if drawingClosed { app.buttons["react.draw"].tap(); XCTAssertTrue(paper.waitForExistence(timeout: patience)); sleep(2) }
        app.staticTexts["Draw your own"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.95)))
        let swiped = paper.waitForNonExistence(timeout: 8)
        print("PROBE empty drawing swiped away: \(swiped)")
        XCTAssertTrue(swiped, "the empty drawing sheet can't be swiped away")
    }
    /// The same for sheets at full height, which reach up beside a shut iPhone Duo's clock (anyhoo#1444): two that open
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
        look(app, at: app.buttons["picker.send"], "picker")
        app.buttons["picker.send"].tap()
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
    func testTheClockStaysReadable() { onEveryScreen(except: "wheel") { $0.expect($0.clockStaysReadable()) } }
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
