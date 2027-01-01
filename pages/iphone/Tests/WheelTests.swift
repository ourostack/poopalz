import XCTest

@MainActor final class WheelTests: XCTestCase {
    private let app = XCUIApplication()
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testDroppingOne() {
        continueAfterFailure = false
        app.launch()
        app.open(URL(string: "poopalz-pages://open/drop")!)
        see(app.staticTexts["To all 2 pals"])
        picture(look)
        press("😷 Stanky")
        see(app.staticTexts["“Bada-Bing, Bada-Boom, Sam has cleared the room 😷💩”"])
        press("🎲 Another line")
        see(app.staticTexts["“🕯️ Sam needs a candle. Maybe two.\u{00A0}😷”"])
        press("Write your own")
        let field = app.textFields["Your own words"]
        see(field)
        field.tap()
        field.typeText("Worth the wait\n")
        see(app.staticTexts["“Worth the wait”"])
        press("Pick who gets it")
        press("Maya")
        see(app.staticTexts["To Maya"])
        picture("\(look)-picking")
        press("Done")
        press("Send")
        see(app.staticTexts["The loo"])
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
