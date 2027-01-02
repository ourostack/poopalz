import XCTest

@MainActor final class ToiletTests: XCTestCase {
    private let app = XCUIApplication.fresh()
    /// "light" or "dark". press.sh sets the simulator to it first, because XCUIDevice's own switch did nothing there.
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testAReactionChangesTheRow() {
        continueAfterFailure = false
        app.launch()
        app.open(URL(string: "poopalz-pages://open/toilet")!)
        see(app.staticTexts["🙌 Maya"])
        // The iPhone kit says a row's title and the line under it as one.
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "Felix.*dropped a stanky one · [67] minutes ago")).firstMatch.exists)
        see(app.staticTexts["“Open a window. Open them all.”"])
        picture(look)
        press("React 🙌")
        see(app.staticTexts["🙌 You, Maya"])
        picture("\(look)-reacted")
        press("Take back 🙌")
        see(app.staticTexts["🙌 Maya"])
        see(app.buttons["Me too!"].firstMatch)
        app.buttons["Me too!"].firstMatch.tap()
        press("Never mind")
        press("Barge in on Felix")
        see(app.staticTexts["Felix's loo"])
    }

    /// Sam's own feed, from a server that PressedBrain.swift makes up.
    func testSomebodySignedInSeesTheirOwn() {
        continueAfterFailure = false
        app.open(URL(string: "poopalz-pages://open/toilet?as=sam")!)
        see(app.staticTexts["“Never trust the green salsa.”"])
        XCTAssertFalse(app.staticTexts["“Open a window. Open them all.”"].exists)
        picture("signedin-\(look)")
        press("React 🙌")
        see(app.staticTexts["🙌 You"])
        press("Show older")
        press("React 🙌")
        see(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Couldn’t send that reaction")).firstMatch)
        picture("signedin-failed-\(look)")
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
        picture.name = "toilet-\(name)"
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
