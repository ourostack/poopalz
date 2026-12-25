import OuroFeel
import XCTest

/// Throwaway: does Feel catch the news sheet at launch?
@MainActor
final class UnaskedProbe: XCTestCase {
    func testNothingOpensUnasked() {
        continueAfterFailure = true
        for (name, extra) in [("ordinary", []), ("updated", ["-PoopalzUpdated", "YES"])] {
            let app = XCUIApplication()
            app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES"] + extra
            app.launch()
            let result = OuroFeel(app).nothingOpensUnasked()
            print("UNASKED \(name) \(result.text)")
            XCTAssertTrue(result.passed, "\(name): \(result.text)")
        }
    }

    /// What accessibility reads on each main screen, for counting how much each one asks of somebody.
    func testTrees() {
        continueAfterFailure = true
        for (tab, extra) in [("hello", []), ("wheel", []), ("picker", []), ("dropped", []), ("feed", []), ("pals", []), ("me", [])] as [(String, [String])] {
            let app = XCUIApplication()
            app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES"] + extra
            if tab != "hello" {
                app.launchArguments += ["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES",
                                        "-PoopalzTab", ["picker", "dropped"].contains(tab) ? "wheel" : tab]
            }
            app.launch()
            sleep(4)
            if ["picker", "dropped"].contains(tab) { app.buttons["wheel.drop"].tap(); sleep(3) }
            if tab == "dropped" { app.buttons["picker.send"].tap(); sleep(4) }
            print("<<<TREE \(tab)\n\(app.debugDescription)\nTREE>>>")
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "tree-\(tab)"
            shot.lifetime = .keepAlways
            add(shot)
        }
    }
}
