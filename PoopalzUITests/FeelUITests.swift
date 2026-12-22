import OuroFeel
import XCTest

/// Ouro Feel on every main screen, on every pull request, so before every TestFlight build. Each test runs one check on
/// every screen; to add a screen, add it to `screens`.
@MainActor
final class FeelUITests: XCTestCase {
    /// What `-PoopalzTab` opens, and what shows once it has.
    private static let screens = [("wheel", "wheel.drop"), ("feed", "feed.react"), ("pals", "pals.addButton"), ("me", "me.count")]

    private func onEveryScreen(_ check: (OuroFeel) -> Void) {
        continueAfterFailure = true
        for (tab, landmark) in Self.screens {
            XCTContext.runActivity(named: tab) { _ in
                let app = XCUIApplication()
                app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES",
                                       "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES", "-PoopalzTab", tab]
                app.launch()
                XCTAssertTrue(app.descendants(matching: .any)[landmark].firstMatch.waitForExistence(timeout: 45), "\(tab) didn't open")
                check(OuroFeel(app))
            }
        }
    }

    func testEverythingSitsInsideTheWindow() { onEveryScreen { $0.expect($0.insideWindow(poses: [.portrait])) } }
    func testNothingPansSideways() { onEveryScreen { $0.expect($0.viewportHolds(poses: [.portrait])) } }
    func testEveryTargetIsBigEnough() { onEveryScreen { $0.expect($0.targetsBigEnough(poses: [.portrait])) } }
    func testNothingMovesAtRest() { onEveryScreen { $0.expect($0.stillWhileIdle(poses: [.portrait])) } }
}
