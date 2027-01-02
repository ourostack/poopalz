import XCTest

@MainActor final class SettingsTests: XCTestCase {
    private let app = XCUIApplication.fresh()
    /// "light" or "dark". press.sh sets the simulator to it first, because XCUIDevice's own switch did nothing there.
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testItAsksBeforeAnythingIsLost() {
        continueAfterFailure = false
        app.open(URL(string: "poopalz-pages://open/settings")!)
        see(app.staticTexts["Your log, your business"])
        picture(look)
        press("Turn off reports")
        see(app.buttons["Turn on reports"])
        press("Turn off backup")
        see(app.staticTexts["Stop backing up?"])
        picture("\(look)-question")
        press("Cancel")
        press("Turn off backup")
        press("Stop")
        see(app.buttons["Turn on backup"])
        press("Delete all log data")
        press("Delete log")
        let gone = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Your log is gone. Fresh start!'")).firstMatch
        see(gone)
        press("Set up “pooping?”")
        see(app.staticTexts["A nudge while you scroll"])
        press("Back")
        see(app.staticTexts["Your log, your business"])
        // Nobody is signed in here, so our server hears nothing.
        press("Sign out")
        see(app.staticTexts["Sign out?"])
        // A button that has just turned into another one does nothing for a second.
        Thread.sleep(forTimeInterval: 1.2)
        press("Sign out")
        // It leads to signing in, whose text field waits for ouro-ui-apple#949.
        XCTAssertTrue(app.staticTexts["Your log, your business"].waitForNonExistence(timeout: 30), "signing out stayed on the page")
        app.open(URL(string: "poopalz-pages://open/settings?show=sources")!)
        see(app.staticTexts["Where our health facts come from"])
        picture("\(look)-sources")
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
        picture.name = "settings-\(name)"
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
