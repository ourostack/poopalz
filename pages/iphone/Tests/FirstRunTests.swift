import XCTest

@MainActor final class FirstRunTests: XCTestCase {
    private let app = XCUIApplication.fresh()
    /// "light" or "dark". press.sh sets the simulator to it first, because XCUIDevice's own switch did nothing there.
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testYouBringAPal() {
        continueAfterFailure = false
        // Made-up people, so nobody signs in to the real server. The steps before this one have a text field, which waits for ouro-ui-apple#949.
        app.open(URL(string: "poopalz-pages://open/hello?step=pal")!)
        see(app.staticTexts["Noa invited you"])
        picture("\(look)-pal")
        press("Be pals with Noa")
        see(app.staticTexts["You and Noa are a duo!"])
        see(app.staticTexts["Want to know when Noa drops one?"])
        picture("\(look)-duo")
        // A button that has just turned into another one does nothing for a second.
        Thread.sleep(forTimeInterval: 1)
        press("Yes, ping me")
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        see(allow)
        allow.tap()
        XCTAssertTrue(app.staticTexts["You and Noa are a duo!"].waitForNonExistence(timeout: 30), "it stayed on the page")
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
        picture.name = "firstrun-\(name)"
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
