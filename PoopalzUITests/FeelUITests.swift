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
                    // Not open by now is a longer freeze, or a tap the simulator lost while Poopalz went on answering (#358).
                    guard app.descendants(matching: .any)[landmark].firstMatch.waitForExistence(timeout: patience) else { return XCTFail("Settings didn't open in \(Int(patience)) s") }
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
    func testProbeTheBattery() {
        onEveryScreen(except: ["wheel", "dropped", "pals", "me", "settings"]) { feel in
            let bars = XCUIApplication(bundleIdentifier: "com.apple.springboard").statusBars
            for bar in bars.allElementsBoundByIndex {
                print("PROBE bar \(bar.frame)")
                for part in bar.descendants(matching: .any).allElementsBoundByIndex {
                    print("PROBE part type=\(part.elementType.rawValue) label=\"\(part.label)\" id=\"\(part.identifier)\" value=\"\(String(describing: part.value))\" \(part.frame)")
                }
            }
            let result = feel.clockStaysReadable()
            feel.record(result)
            print("PROBE \(result.passed ? "PASSED" : "FAILED") \(result.text)")
            let window = XCUIApplication().windows.firstMatch
            let shots = ProbeShots()
            let timer = Timer(timeInterval: 0.4, repeats: true) { _ in
                MainActor.assumeIsolated {
                    guard shots.taken.count < 14 else { return }
                    shots.taken.append(XCUIScreen.main.screenshot())
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)), withVelocity: .slow, thenHoldForDuration: 1)
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)), withVelocity: .slow, thenHoldForDuration: 1)
            timer.invalidate()
            for (index, taken) in shots.taken.enumerated() {
                let shot = XCTAttachment(screenshot: taken)
                shot.name = "pull-\(index)"
                shot.lifetime = .keepAlways
                self.add(shot)
            }
        }
    }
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

@MainActor private final class ProbeShots { var taken: [XCUIScreenshot] = [] }
