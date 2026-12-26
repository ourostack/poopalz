import XCTest

/// Taps each sheet's X where it is on the glass, and says what happened. It judges nothing: a person watches the films.
@MainActor
final class CloseCheck: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES",
                               "-PoopalzSeedPals", "YES", "-PoopalzCrowd", "5"]
        app.launch()
        return app
    }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tapTheX(_ app: XCUIApplication, _ id: String, _ name: String) {
        let close = app.buttons[id].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: patience))
        sleep(4)
        let at = close.frame, window = app.windows.firstMatch.frame
        print("[close-check] \(name): X at \(at), window \(window), hittable \(close.isHittable)")
        keep("\(name)-1-before")
        // A finger at that point of the screen, whatever lies there: not the button's own tap.
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: at.midX - app.frame.minX, dy: at.midY - app.frame.minY)).tap()
        print("[close-check] \(name): tapped \(at.midX), \(at.midY)")
        sleep(2)
        keep("\(name)-2-after")
        sleep(4)
        keep("\(name)-3-later")
        print("[close-check] \(name): sheet still there \(close.exists), app state \(app.state.rawValue)")
    }

    func testPicker() {
        let app = launch()
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        app.buttons["wheel.drop"].tap()
        tapTheX(app, "picker.close", "picker")
    }

    func testDrawing() {
        let app = launch()
        for id in ["wheel.drop", "picker.send", "play.react", "react.draw"] {
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: patience), id)
            app.buttons[id].tap()
        }
        tapTheX(app, "draw.close", "drawing")
    }
}
