import XCTest

@MainActor final class WheelTests: XCTestCase {
    private let app = XCUIApplication.fresh()
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testDroppingOne() throws {
        try XCTSkipIf(look == "still-light")
        continueAfterFailure = false
        app.open(URL(string: "poopalz-pages://open/drop")!)
        see(app.staticTexts["To all 2 pals"])
        picture(look)
        // He wakes, moves and says things, and is still there after a poke and a pull.
        let poo = app.descendants(matching: .any)["poo"].firstMatch
        see(poo)
        let him = poo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        him.tap()
        picture("\(look)-poked")
        him.press(forDuration: 0.05, thenDragTo: poo.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        see(poo)
        let wheel = app.descendants(matching: .any)["Poo wheel"].firstMatch
        see(wheel)
        // A place on the ring, in slices from the top.
        func at(_ slices: Double) -> XCUICoordinate {
            let angle = slices * 2 * .pi / 13
            return wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.5 + 0.39 * sin(angle), dy: 0.5 - 0.39 * cos(angle)))
        }
        at(-5).tap()
        see(app.buttons["Send, with #stanky"])
        // Its name shows before it has come to rest.
        Thread.sleep(forTimeInterval: 1.2)
        // Up the ring's right side and back down it: the wheel turns, and the page it's on doesn't scroll.
        let place = wheel.frame
        at(4).press(forDuration: 0.05, thenDragTo: at(2), withVelocity: .slow, thenHoldForDuration: 0.3)
        see(app.buttons["Send, with #splash"])
        XCTAssertEqual(wheel.frame.midY, place.midY, accuracy: 1, "the page scrolled")
        Thread.sleep(forTimeInterval: 1.2)
        at(2).press(forDuration: 0.05, thenDragTo: at(4), withVelocity: .slow, thenHoldForDuration: 0.3)
        see(app.buttons["Send, with #stanky"])
        XCTAssertEqual(wheel.frame.midY, place.midY, accuracy: 1, "the page scrolled")
        see(app.staticTexts["“Bada-Bing, Bada-Boom, Sam has cleared the room 😷💩”"])
        press("🎲 Another line")
        see(app.staticTexts["“🕯️ Sam needs a candle. Maybe two.\u{00A0}😷”"])
        for (one, other) in [(app.staticTexts["To all 2 pals"], app.buttons["Pick who gets it"]), (app.buttons["🎲 Another line"], app.buttons["Write your own"])] {
            see(other)
            XCTAssertEqual(one.frame.midY, other.frame.midY, accuracy: 4, "not side by side: \(one) and \(other)")
        }
        press("Pick who gets it")
        press("Maya")
        see(app.staticTexts["To Maya"])
        picture("\(look)-picking")
        press("Done")
        press("Send, with #stanky")
        press("Flush 🚽")
        see(app.staticTexts["Want to know when your pals poo?"])
        see(app.staticTexts["Quick question, just down there. No ads. Ever."])
        down()
        picture("\(look)-pings")
        press("Yes, ping me")
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        see(allow)
        allow.tap()
        see(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'How was the one'")).firstMatch)
        // Opened again by a link that names a kind, it still knows the last line sent.
        Thread.sleep(forTimeInterval: 1)
        app.terminate()
        app.open(URL(string: "poopalz-pages://open/drop?kind=stanky&idea=yours")!)
        see(app.buttons["Send, with #stanky"])
        see(app.staticTexts["“🦨 A skunk just complimented Sam.\u{00A0}😷”"])
        see(app.staticTexts["Your idea: a poo with a little hat"])
        down()
        picture("\(look)-idea")
    }

    /// It says so in the loo, and then on the page for as long as one waits.
    func testWithNoSignal() throws {
        try XCTSkipIf(look == "still-light")
        continueAfterFailure = false
        app.open(URL(string: "poopalz-pages://open/drop?kind=stanky&signal=none")!)
        see(app.staticTexts["Offline: drops still go in your private log."])
        press("Send, with #stanky")
        see(app.staticTexts["Will tell your pals when you're back online with Poopalz open."])
        picture("\(look)-no-signal-loo")
        press("Flush 🚽")
        see(app.staticTexts["1 drop waiting to tell your pals"])
        down()
        picture("\(look)-no-signal")
    }

    /// A pal who has just been drops in, and he tells you.
    func testAVisit() throws {
        try XCTSkipIf(look == "still-light")
        app.open(URL(string: "poopalz-pages://open/drop?visit=yes")!)
        see(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Your poo, with Felix’s #stanky, from '")).firstMatch)
        Thread.sleep(forTimeInterval: 1)
        picture("\(look)-visit")
    }

    /// Down the page's edge, because a finger on the wheel turns it.
    private func down() {
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.7))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.2)))
    }

    func testStandingStill() throws {
        try XCTSkipUnless(look == "still-light", "press.sh turns on Reduce Motion for this one")
        app.launch()
        app.open(URL(string: "poopalz-pages://open/drop")!)
        see(app.staticTexts["To all 2 pals"])
        see(app.descendants(matching: .any)["poo"].firstMatch)
        picture(look)
    }

    private func see(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 30), "never saw \(element)")
    }

    private func press(_ label: String) {
        see(app.buttons[label])
        app.buttons[label].tap()
    }

    private func picture(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "wheel-\(name)"
        picture.lifetime = .keepAlways
        add(picture)
    }
}
