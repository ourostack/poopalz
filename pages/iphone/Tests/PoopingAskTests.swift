import XCTest

@MainActor final class PoopingAskTests: XCTestCase {
    private let app = XCUIApplication()
    /// "light" or "dark". press.sh sets the simulator to it first, because XCUIDevice's own switch did nothing there.
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testItAsksForPingsThenSetsUpAndShowsOne() {
        continueAfterFailure = false
        app.open(URL(string: "poopalz-pages://open/pooping")!)
        see(app.staticTexts["A nudge while you scroll"])
        see(app.staticTexts["First, turn on pings"])
        picture("\(look)-pings")
        press("Turn on pings")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow"]
        see(allow)
        allow.tap()
        see(app.buttons["Try it now"])
        see(app.buttons["Open Shortcuts"])
        picture(look)
        press("Try it now")
        // iOS doesn't say what kind of element a banner is, and it has changed.
        let question = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'pooping?'")).firstMatch
        see(question)
        question.tap()
        // Its page is the wheel's, whoever has drawn it by now.
        XCTAssertTrue(app.staticTexts["A nudge while you scroll"].waitForNonExistence(timeout: 30), "the tap stayed on the page")
        XCTAssertEqual(app.state, .runningForeground, "the tap closed the app")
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
        let screenshot = app.screenshot()
        XCTAssertEqual(isDark(screenshot), look == "dark", "\(name) isn't \(look)")
        let picture = XCTAttachment(screenshot: screenshot)
        picture.name = "poopingask-\(name)"
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// The whole picture as one grey pixel: the page is mostly its background.
    private func isDark(_ screenshot: XCUIScreenshot) -> Bool {
        var grey: UInt8 = 0
        let pixel = CGContext(data: &grey, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        pixel?.interpolationQuality = .medium
        pixel?.draw(screenshot.image.cgImage!, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return grey < 128
    }
}
