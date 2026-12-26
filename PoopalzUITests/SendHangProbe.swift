import XCTest

/// Throwaway: how long the app takes to answer after Send closes the picker, many times over.
@MainActor
final class SendHangProbe: XCTestCase {
    func testSendOverAndOver() {
        continueAfterFailure = true
        executionTimeAllowance = 3000
        for round in 1...40 {
            let app = XCUIApplication()
            app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES", "-PoopalzTab", "wheel"]
            app.launch()
            guard app.buttons["wheel.drop"].waitForExistence(timeout: 60) else { print("PROBE \(round) no wheel"); continue }
            app.buttons["wheel.drop"].tap()
            guard app.buttons["picker.send"].waitForExistence(timeout: 60) else { print("PROBE \(round) no picker"); continue }
            app.buttons["picker.send"].tap()
            let began = Date.now
            let there = app.descendants(matching: .any)["celebration.done"].firstMatch.waitForExistence(timeout: 90)
            print("PROBE \(round) \(there ? "there" : "NEVER") after \(String(format: "%.1f", Date.now.timeIntervalSince(began))) s")
        }
    }
}
