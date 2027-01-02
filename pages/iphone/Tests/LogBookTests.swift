import XCTest

@MainActor final class LogBookTests: XCTestCase {
    private let app = XCUIApplication.fresh()
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testAddingOneFromEarlier() {
        continueAfterFailure = false
        app.launch()
        app.open(URL(string: "poopalz-pages://open/log")!)
        see(app.staticTexts["Your log"])
        see(app.buttons["Spicy"])
        picture(look)
        press("Add one from earlier")
        see(app.staticTexts["When was it?"])
        picture("\(look)-earlier")
        press("Day before")
        press("Show my pals: yes")
        see(app.staticTexts["It stays in your private log."])
        // Five places round the ring, which has 13.
        let wheel = app.descendants(matching: .any)["Poo wheel"].firstMatch, angle = -5 * 2 * Double.pi / 13
        wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.5 + 0.39 * sin(angle), dy: 0.5 - 0.39 * cos(angle))).tap()
        see(app.buttons["Add it, with #stanky"])
        picture("\(look)-picked")
        press("Add it, with #stanky")
        see(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Added to '")).firstMatch)
        see(app.buttons["Stanky"])
        picture("\(look)-added")
        press("Stanky")
        see(app.staticTexts["1 is hard, 4 is smooth, 7 is watery. Tap the closest."])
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
        picture.name = "logbook-\(name)"
        picture.lifetime = .keepAlways
        add(picture)
    }
}
