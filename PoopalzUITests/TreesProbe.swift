import XCTest

/// Throwaway: what accessibility reads on each main screen, top to bottom, for counting how much each one asks of somebody.
@MainActor
final class TreesProbe: XCTestCase {
    private func app(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzHighFiveSeconds", "600"] + extra
        app.launch()
        sleep(4)
        return app
    }

    private func save(_ name: String, _ app: XCUIApplication) {
        print("<<<TREE \(name)\n\(app.debugDescription)\nTREE>>>")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "tree-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The first look, then every look on the way to the page's end.
    private func saveDown(_ name: String, _ app: XCUIApplication) {
        save("\(name)-0", app)
        var last = app.debugDescription
        for look in 1...8 {
            app.swipeUp(velocity: .slow)
            sleep(1)
            let now = app.debugDescription
            if now == last { return }
            last = now
            save("\(name)-\(look)", app)
        }
    }

    func testTrees() {
        continueAfterFailure = true
        saveDown("hello", app([]))
        let home = ["-PoopalzSkipOnboarding", "YES"], seeded = home + ["-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES"]
        for tab in ["feed", "pals", "me"] { saveDown(tab, app(seeded + ["-PoopalzTab", tab])) }
        saveDown("pals-empty", app(home + ["-PoopalzTab", "pals"]))
        let wheel = app(seeded)
        save("wheel-0", wheel)
        wheel.buttons["wheel.drop"].tap()
        sleep(3)
        save("picker-0", wheel)
        wheel.buttons["picker.send"].tap()
        sleep(4)
        save("dropped-0", wheel)
        wheel.buttons["celebration.done"].tap()
        sleep(3)
        saveDown("details", wheel)
    }
}
