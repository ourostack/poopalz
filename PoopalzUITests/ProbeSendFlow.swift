import XCTest

/// Probe for ourostack/ouro-ui#7235: pictures of the send flow, on made-up pals. Never merged.
@MainActor
final class ProbeSendFlow: XCTestCase {
    func testPictures() {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES",
                               "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES", "-PoopalzCrowd", "5"]
        app.launch()
        func shot(_ name: String) {
            sleep(3)
            let a = XCTAttachment(screenshot: app.screenshot())
            a.name = "probe-\(name)"
            a.lifetime = .keepAlways
            add(a)
        }
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        shot("1-opened")
        let wheel = app.buttons["wheel.drop"]
        wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -0.4))
            .press(forDuration: 0.1, thenDragTo: wheel.coordinate(withNormalizedOffset: CGVector(dx: 1.4, dy: 0.5)))
        shot("2-turned")
        app.buttons["wheel.drop"].tap()
        XCTAssertTrue(app.buttons["picker.send"].waitForExistence(timeout: patience))
        shot("3-next")
        app.buttons["picker.send"].tap()
        XCTAssertTrue(app.buttons["celebration.done"].waitForExistence(timeout: patience))
        shot("4-sent")
        app.buttons["play.react"].tap()
        shot("5-react")
    }
}
