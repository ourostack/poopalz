import XCTest

@MainActor final class PalListTests: XCTestCase {
    private let app = XCUIApplication()
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    override func setUp() { continueAfterFailure = false }

    func testPeopleMoveAsYouAnswerAndAsk() {
        open("pals")
        see("2 people want in")
        see("Felix 🔥 4")
        picture(look)
        press("Not now, Kim")
        see("Someone wants in")
        press("Be pals with Noa")
        see("Your pals (3)")
        reach(app.buttons["Add Lee"])
        picture("\(look)-further")
        press("Add Lee")
        see("On Poopalz, hasn't said yes yet")
        picture("\(look)-asked")
    }

    func testItAsksBeforeAPalGoes() {
        open("pals")
        press("More about Felix")
        press("Remove Felix")
        see("Remove Felix?")
        picture("\(look)-question")
        press("Remove")
        see("Your pals (1)")
    }

    func testAPalByTheirCode() {
        open("pals")
        press("Add a pal")
        let who = app.textFields.firstMatch
        XCTAssertTrue(who.waitForExistence(timeout: 30))
        who.tap()
        who.typeText("zoe4you")
        picture("\(look)-add")
        press("Add pal")
        see("Your pals (3)")
    }

    func testAnInviteAsksFirst() {
        open("pals?invite=zoe4you")
        see("Add a pal?")
        picture("\(look)-invited")
        press("Add pal, Zoe")
        see("Your pals (3)")
    }

    private func open(_ page: String) {
        app.launch()
        app.open(URL(string: "poopalz-pages://open/\(page)")!)
    }

    private func see(_ words: String) {
        XCTAssertTrue(app.staticTexts[words].waitForExistence(timeout: 30), "never saw \(words)")
    }

    private func press(_ name: String) {
        let button = app.buttons[name]
        reach(button)
        button.tap()
    }

    /// Up the page until it can be pressed.
    private func reach(_ button: XCUIElement) {
        XCTAssertTrue(button.waitForExistence(timeout: 30), "never saw \(button)")
        for _ in 0..<8 where !button.isHittable { app.swipeUp(velocity: .slow) }
    }

    private func picture(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "pallist-\(name)"
        picture.lifetime = .keepAlways
        add(picture)
    }
}
