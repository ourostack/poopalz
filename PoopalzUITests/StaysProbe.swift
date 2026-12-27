import OuroFeel
import XCTest

/// Probe for ouro-ui-core#245: does "How was it?" stay open after one answer?
@MainActor final class StaysProbe: XCTestCase {
    func testHowWasItStaysOpen() {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES"]
        app.launch()
        for id in ["wheel.drop", "picker.send", "celebration.done"] {
            let button = app.buttons[id]
            XCTAssertTrue(button.waitForExistence(timeout: 60), "\(id) never came")
            button.tap()
        }
        let later = app.buttons["onboarding.skipNotify"]
        if later.waitForExistence(timeout: 5) { later.tap() }
        let how = app.buttons["wheel.howWasIt"]
        XCTAssertTrue(how.waitForExistence(timeout: 60), "no way to say how it went")
        how.tap()
        let feel = OuroFeel(app)
        let result = feel.staysOpen(afterPicking: app.buttons["bristol.4"], with: app.buttons["details.done"])
        print("STAYS \(result.passed) \(result.text)")
        feel.expect(result)
    }
}
