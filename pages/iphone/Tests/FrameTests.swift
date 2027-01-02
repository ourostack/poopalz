import XCTest

@MainActor final class FrameTests: XCTestCase {
    private let app = XCUIApplication()
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testGoingBetweenTabs() {
        continueAfterFailure = false
        // Nobody is signed in, so the app itself opens on first run. A link still shows the tabs, with made-up people.
        app.launch()
        see(app.buttons["Say hi to the pals"])
        app.open(URL(string: "poopalz-pages://open/drop")!)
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
        tapLink("poopalz-pages://open/drop", until: app.staticTexts["To Maya"])
    }

    /// Hands a link to the app as it was left. `app.open` would start it again, and it would forget who it goes to.
    private func tapLink(_ link: String, until shown: XCUIElement) {
        XCUIDevice.shared.system.open(URL(string: link)!)
        // Some versions of iOS ask first, however late on a slow machine.
        let yes = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"].firstMatch
        let end = Date().addingTimeInterval(60)
        var answered = false
        while !shown.waitForExistence(timeout: 1), Date() < end { if !answered, yes.exists { yes.tap(); answered = true } }
        XCTAssertTrue(shown.exists, "\(link) never got there")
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
