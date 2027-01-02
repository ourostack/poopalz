import XCTest

@MainActor final class IdeasTests: XCTestCase {
    private let app = XCUIApplication.fresh()
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testAnIdeaFromStartToFinish() {
        continueAfterFailure = false
        app.launch()
        app.open(URL(string: "poopalz-pages://open/ideas")!)
        see(app.staticTexts["Got an idea?"])
        let paper = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Your idea' AND elementType IN %@",
                                                                          [XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue])).firstMatch
        see(paper)
        see(says("a different plop for every kind"))
        picture(look)
        paper.tap()
        paper.typeText("a poo with a tiny hat")
        see(says("Everyone can see your idea, without your name."))
        scrollsWithTheKeyboardUp()
        press(app.buttons["Send"].firstMatch)
        see(app.staticTexts["Yours"])
        // It looks again when you come back to the app, and the made-up board has its answer the second time.
        let answer = app.buttons["Is this what you meant?"].firstMatch
        for _ in 0..<3 where !answer.waitForExistence(timeout: 3) {
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 1)
            app.activate()
        }
        press(answer)
        see(app.buttons["Yes, that!"])
        see(app.staticTexts["Your idea"])
        picture("\(look)-question")
        press(app.buttons["Yes, that!"])
        see(says("We'll tell you when it's in the app."))
        see(app.staticTexts["Got an idea?"])
        press(app.buttons["Take it down"].firstMatch)
        XCTAssertTrue(app.staticTexts["Yours"].waitForNonExistence(timeout: 30), "it's still there")
        press(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Show me'")).firstMatch)
        see(app.descendants(matching: .any)["Poo wheel"].firstMatch)
    }

    private func scrollsWithTheKeyboardUp() {
        see(app.keyboards.firstMatch)
        let title = app.staticTexts["Got an idea?"], top = title.frame.minY
        let start = app.staticTexts["New in Poopalz"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -80)), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertLessThan(title.frame.minY, top - 20, "it didn't scroll with the keyboard up")
    }

    private func says(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    private func see(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 30), "never saw \(element)")
    }

    /// Scrolls to it, and taps.
    private func press(_ button: XCUIElement) {
        see(button)
        for _ in 0..<5 where !button.isHittable { app.swipeUp() }
        Thread.sleep(forTimeInterval: 0.5)
        button.tap()
    }

    private func picture(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "ideas-\(name)"
        picture.lifetime = .keepAlways
        add(picture)
    }
}
