import XCTest

@MainActor final class PoopingAskTests: XCTestCase {
    private let app = XCUIApplication.fresh()
    /// "light" or "dark". press.sh sets the simulator to it first, because XCUIDevice's own switch did nothing there.
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testItShowsOneAndEndsFirstRun() {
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
        see(app.descendants(matching: .any)["Poo wheel"].firstMatch)

        // First run's version, which needs the ready-made shortcut. Pings are on by now.
        Thread.sleep(forTimeInterval: 1)
        app.terminate()
        app.launchArguments = ["-ReadyMade", "YES"]
        app.open(URL(string: "poopalz-pages://open/pooping?firstRun=yes")!)
        see(app.staticTexts["One last thing: “pooping?”"])
        see(app.staticTexts["Set it up"])
        picture("\(look)-firstrun")
        press("Add it in Shortcuts")
        // iOS can suspend it before anything here sees it running in the background.
        let end = Date(timeIntervalSinceNow: 30)
        while app.state == .runningForeground, Date() < end { _ = app.wait(for: .runningBackground, timeout: 1) }
        XCTAssertNotEqual(app.state, .runningForeground, "Shortcuts didn't open")
        app.activate()
        see(app.staticTexts["Now let it run"])
        picture("\(look)-firstrun-back")
        // What Shortcuts opens once it has run.
        tapLink("poopalz-pages://open/pooping?ran=yes", until: app.staticTexts["It runs! Is Automation on?"])
        // The "pooping?" it shows covers the title for a while.
        _ = question.waitForNonExistence(timeout: 15)
        picture("\(look)-firstrun-works")
        press("It’s on, let’s go")
        XCTAssertTrue(app.staticTexts["It runs! Is Automation on?"].waitForNonExistence(timeout: 30), "“Let's go” stayed on the page")
        XCTAssertEqual(app.state, .runningForeground, "“Let's go” closed the app")
    }

    /// Opens a link with the app as it was left. `app.open` would start the app over.
    private func tapLink(_ link: String, until shown: XCUIElement) {
        XCUIDevice.shared.system.open(URL(string: link)!)
        // Some versions of iOS ask first, however late on a slow machine.
        let yes = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"].firstMatch
        let end = Date(timeIntervalSinceNow: 30)
        var answered = false
        while !shown.waitForExistence(timeout: 1), Date() < end { if !answered, yes.exists { yes.tap(); answered = true } }
        XCTAssertTrue(shown.exists, "\(link) never got there")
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
