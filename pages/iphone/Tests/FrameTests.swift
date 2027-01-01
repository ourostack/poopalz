import XCTest

@MainActor final class FrameTests: XCTestCase {
    private let app = XCUIApplication()
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testGoingBetweenTabs() {
        continueAfterFailure = false
        app.launch()
        see(app.staticTexts["To all 2 pals"])
        picture(look)
        press("Pick who gets it")
        press("Maya")
        press("Done")
        see(app.staticTexts["To Maya"])
        press("Feed")
        see(app.buttons["Feed, showing"])
        see(app.staticTexts["🙌 Maya"])
        picture("\(look)-feed")
        press("React 🙌")
        see(app.staticTexts["🙌 You, Maya"])
        press("Drop")
        see(app.staticTexts["To Maya"])
        press("Feed")
        see(app.staticTexts["🙌 You, Maya"])
        tapLink("poopalz-pages://open/drop")
        see(app.staticTexts["To Maya"])
    }

    /// Hands a link to the app as it was left. `app.open` would start it again, and it would forget who it goes to.
    private func tapLink(_ link: String) {
        XCUIDevice.shared.system.open(URL(string: link)!)
        // Some versions of iOS ask first.
        let yes = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"].firstMatch
        if yes.waitForExistence(timeout: 5) { yes.tap() }
    }

    private func see(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 30), "never saw \(element)")
    }

    private func press(_ label: String) {
        // A button that has just come does nothing for a second.
        Thread.sleep(forTimeInterval: 1.2)
        see(app.buttons[label])
        app.buttons[label].tap()
    }

    private func picture(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "frame-\(name)"
        picture.lifetime = .keepAlways
        add(picture)
    }
}
