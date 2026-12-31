import XCTest

@MainActor final class ToiletTests: XCTestCase {
    private let app = XCUIApplication()

    func testAReactionChangesTheRow() {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .light
        app.launch()
        for look in ["light", "dark"] {
            XCUIDevice.shared.appearance = look == "dark" ? .dark : .light
            see(app.staticTexts["🙌 Maya"])
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "dropped a stanky one · [67] minutes ago")).firstMatch.exists)
            picture(look)
            press("React 🙌")
            see(app.staticTexts["🙌 You, Maya"])
            picture("\(look)-reacted")
            press("Take back 🙌")
            see(app.staticTexts["🙌 Maya"])
        }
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
        picture.name = "toilet-\(name)"
        picture.lifetime = .keepAlways
        add(picture)
    }
}
