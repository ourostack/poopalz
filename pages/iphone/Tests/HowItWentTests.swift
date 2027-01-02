import XCTest

@MainActor final class HowItWentTests: XCTestCase {
    private let app = XCUIApplication.fresh()
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testSayingHowItWent() {
        continueAfterFailure = false
        app.launch()
        app.open(URL(string: "poopalz-pages://open/how")!)
        see(app.staticTexts["How'd it go?"])
        picture(look)
        let four = "Type 4: Smooth and soft, like a snake"
        press(four)
        see(app.staticTexts["Type 4: smooth and soft, like a snake"])
        XCTAssertTrue(app.buttons[four].isSelected, "the shape doesn't say it's picked")
        press("Blood")
        see(app.buttons["✓ Blood"])
        press("☕️ Coffee")
        see(app.buttons["✓ ☕️ Coffee"])
        picture("\(look)-picked")
        press("🥣 Pick who…")
        see(app.staticTexts["Who can see this one?"])
        XCTAssertFalse(app.buttons["Show them"].isEnabled, "it could show nobody")
        press("Felix (@felix)")
        see(app.buttons["✓ Felix (@felix)"])
        picture("\(look)-bowl")
        press("Show them")
        see(app.buttons["🥣 Shown to Felix"])
        press("Delete this poo")
        see(app.buttons["Keep it"])
        picture("\(look)-deleting")
        press("Keep it")
        see(app.buttons["Delete this poo"])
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
        picture.name = "howitwent-\(name)"
        picture.lifetime = .keepAlways
        add(picture)
    }
}
