import XCTest

@MainActor final class MeTests: XCTestCase {
    private let app = XCUIApplication.fresh()
    /// "light" or "dark". press.sh sets the simulator to it first, because XCUIDevice's own switch did nothing there.
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testTheCountsTheLogAndNobodyNew() {
        continueAfterFailure = false
        app.open(URL(string: "poopalz-pages://open/me")!)
        see(app.staticTexts["@turd_ferguson"])
        see(app.staticTexts["💩 16"])
        picture(look)
        scroll(to: app.staticTexts["You noted blood recently."])
        picture("\(look)-flags")
        // It's right under the report's bars, which say their counts only to a screen reader.
        scroll(to: app.staticTexts["Poopalz helps you notice and nudges you to check. It doesn't diagnose anything."])
        see(app.descendants(matching: .any)["Your usual: 0 hard, 11 middle, 0 loose"])
        picture("\(look)-report")
        // The log it opens is the one that is here.
        press("Export my log")
        see(app.staticTexts["16 drops, with any Bristol types and things you noticed. Made on this device; you choose where it goes."])
        press("Back")
        scroll(to: app.staticTexts["The 45 Club"])
        picture("\(look)-end")
        app.open(URL(string: "poopalz-pages://open/me?show=empty")!)
        see(app.staticTexts["Drop your first one and your report starts here. It's private, and Poopalz can't read it."])
        XCTAssertFalse(app.buttons["Export my log"].isEnabled)
        picture("\(look)-empty")
    }

    /// Until it can be tapped, which is when it is on the screen.
    private func scroll(to element: XCUIElement) {
        see(element)
        for _ in 0..<16 where !element.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(element.isHittable, "never reached \(element)")
    }

    private func see(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 30), "never saw \(element)")
    }

    private func press(_ label: String) {
        scroll(to: app.buttons[label])
        app.buttons[label].tap()
    }

    private func picture(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let screenshot = app.screenshot()
        XCTAssertEqual(isDark(screenshot), look == "dark", "\(name) isn't \(look)")
        let picture = XCTAttachment(screenshot: screenshot)
        picture.name = "me-\(name)"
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
