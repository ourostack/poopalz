import XCTest

@MainActor final class LooTests: XCTestCase {
    private let app = XCUIApplication.fresh()
    /// "light" or "dark". press.sh sets the simulator to it first, because XCUIDevice's own switch did nothing there.
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testTheLooSaysWhosHereUntilYouFlush() {
        continueAfterFailure = false
        app.open(URL(string: "poopalz-pages://open/loo")!)
        see(app.staticTexts["Maya and 2 others are in here with you"])
        see(app.staticTexts["3 pooping, 1 watching"])
        seeFaces("Here: you, Maya, having a coffee one, Felix, Priya, phone away, and Maya's pal")
        let throwing = app.buttons["Chuck one"]
        see(throwing)
        // What rained down has come to rest.
        waits(for: "value == '9 on the screen'", of: throwing)
        // High up, where nothing lies that it could grab. By the fifth, one has gone in.
        for _ in 0..<5 {
            throwing.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.05)).tap()
            Thread.sleep(forTimeInterval: 2)
        }
        waits(for: "value == '13 on the screen, 1 in the loo'", of: throwing)
        picture(look)
        press("Flush 🚽")
        // Then it closes by itself, to first run, whose text field waits for ouro-ui-apple#949.
        see(app.staticTexts["Flushed! 🚽"])
        app.open(URL(string: "poopalz-pages://open/loo?people=12")!)
        seeFaces("Here: you, Maya, having a coffee one, Felix, Priya, phone away, 4 of Felix's pals, Maya's pal, and 3 others")
        picture("\(look)-crowd")
    }

    /// The whole row in one line. A label this long can't be asked for by name.
    private func seeFaces(_ line: String) {
        see(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", line)).firstMatch)
    }

    private func see(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 30), "never saw \(element)")
    }

    private func waits(for what: String, of element: XCUIElement) {
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: what), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [done], timeout: 30), .completed, "\(element.value ?? "nothing") isn't \(what)")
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
