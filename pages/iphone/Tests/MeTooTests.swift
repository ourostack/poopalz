import XCTest

@MainActor final class MeTooTests: XCTestCase {
    private let app = XCUIApplication.fresh()
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testSayingWhatItWas() {
        continueAfterFailure = false
        app.launch()
        app.open(URL(string: "poopalz-pages://open/drop")!)
        press("One brewing? Warn them\u{00A0}🚨")
        // A button that has just turned into another one does nothing for a second.
        Thread.sleep(forTimeInterval: 1.2)
        press("It's happening!")
        see(app.staticTexts["What is it?"])
        let wheel = app.descendants(matching: .any)["Poo wheel"].firstMatch, middle = app.buttons["Pick one"]
        see(middle)
        XCTAssertFalse(middle.isEnabled, "one stray tap would send it")
        middle.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.6)).tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(middle.exists, "a tap on the middle picked something")
        picture(look)
        // A place on the ring, in slices from the top.
        func tap(_ slices: Double) {
            let angle = slices * 2 * .pi / 13
            wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.5 + 0.39 * sin(angle), dy: 0.5 - 0.39 * cos(angle))).tap()
        }
        // The one it's on already is a pick too.
        tap(0)
        see(app.buttons["That's it, with #good'ol"])
        tap(-5)
        see(app.buttons["That's it, with #stanky"])
        picture("\(look)-picked")
        press("That's it, with #stanky")
        see(app.buttons["Flush 🚽"])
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
        picture.name = "metoo-\(name)"
        picture.lifetime = .keepAlways
        add(picture)
    }
}
