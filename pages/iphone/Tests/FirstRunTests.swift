import XCTest

@MainActor final class FirstRunTests: XCTestCase {
    private let app = XCUIApplication()
    /// "light" or "dark". press.sh sets the simulator to it first, because XCUIDevice's own switch did nothing there.
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testYouSayHiAndBringAPal() {
        continueAfterFailure = false
        app.open(URL(string: "poopalz-pages://open/hello")!)
        see(app.staticTexts["Because sharing is caring."])
        picture(look)
        press("Say hi to the pals")
        see(app.staticTexts["Who goes there?"])
        // Made-up people from here, so nobody signs in to the real server.
        app.open(URL(string: "poopalz-pages://open/hello?step=name")!)
        see(app.staticTexts["What should your pals call you?"])
        picture("\(look)-name")
        app.open(URL(string: "poopalz-pages://open/hello?step=pal")!)
        see(app.staticTexts["Noa invited you"])
        picture("\(look)-pal")
        press("Be pals with Noa")
        see(app.staticTexts["You and Noa are a duo!"])
        picture("\(look)-duo")
        // A button that has just turned into another one does nothing for a second.
        Thread.sleep(forTimeInterval: 1)
        press("Let's go")
        XCTAssertTrue(app.staticTexts["You and Noa are a duo!"].waitForNonExistence(timeout: 30), "Let's go stayed on the page")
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
