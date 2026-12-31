import XCTest

@MainActor final class PalListTests: XCTestCase {
    private let app = XCUIApplication()
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testPeopleMoveAsYouAnswerAndAsk() {
        continueAfterFailure = false
        app.launch()
        app.open(URL(string: "poopalz-pages://open/pals")!)
        see(app.staticTexts["2 people want in"])
        see(app.staticTexts["Felix 🔥 4"])
        picture(look)
        app.buttons["Not now, Kim"].tap()
        see(app.staticTexts["Someone wants in"])
        app.buttons["Be pals with Noa"].tap()
        see(app.staticTexts["Your pals (3)"])
        see(app.buttons["Add Lee"])
        for _ in 0..<6 where !app.buttons["Add Lee"].isHittable { app.swipeUp() }
        picture("\(look)-further")
        app.buttons["Add Lee"].tap()
        see(app.staticTexts["On Poopalz, hasn't said yes yet"])
        picture("\(look)-asked")
    }

    private func see(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 30), "never saw \(element)")
    }

    private func picture(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "pallist-\(name)"
        picture.lifetime = .keepAlways
        add(picture)
    }
}
