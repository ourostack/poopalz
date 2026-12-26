import XCTest

/// Throwaway: how long the app takes to answer after Send closes the picker. Run many times over.
@MainActor
final class SendHangProbe: XCTestCase {
    func testSend() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES", "-PoopalzTab", "wheel"]
        app.launch()
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: 60), "no wheel")
        app.buttons["wheel.drop"].tap()
        XCTAssertTrue(app.buttons["picker.send"].waitForExistence(timeout: 60), "no picker")
        app.buttons["picker.send"].tap()
        let began = Date.now
        print("PROBE sent")
        let there = app.descendants(matching: .any)["celebration.done"].firstMatch.waitForExistence(timeout: 90)
        print("PROBE answered \(there) after \(String(format: "%.1f", Date.now.timeIntervalSince(began))) s")
    }
}
