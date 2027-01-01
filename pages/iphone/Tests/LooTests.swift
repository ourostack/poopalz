import XCTest

@MainActor final class LooTests: XCTestCase {
    private let app = XCUIApplication()
    /// "light" or "dark". press.sh sets the simulator to it first, because XCUIDevice's own switch did nothing there.
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testTheLooSaysWhosHereUntilYouFlush() {
        continueAfterFailure = false
        app.open(URL(string: "poopalz-pages://open/loo")!)
        see(app.staticTexts["Maya and 2 others are in here with you"])
        see(app.staticTexts["3 pooping, 1 watching"])
        see(app.staticTexts["☕️ Maya"])
        picture(look)
        press("Flush 🚽")
        see(app.staticTexts["Flushed! 🚽"])
        see(app.buttons["Done"])
        picture("\(look)-flushed")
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
        picture.name = "loo-\(name)"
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
