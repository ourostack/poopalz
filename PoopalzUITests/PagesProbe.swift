import OuroFeel
import XCTest

/// Throwaway: every page saved to its end, for Ouro Feel's report of what grew.
@MainActor
final class PagesProbe: XCTestCase {
    private func launch(_ extra: [String]) -> (XCUIApplication, OuroFeel) {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzHighFiveSeconds", "600"] + extra
        app.launch()
        return (app, OuroFeel(app))
    }

    func testPages() {
        continueAfterFailure = true
        let hello = launch([]).1
        sleep(4)
        hello.expect(hello.savePage("First open"))
        let (app, feel) = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES"])
        feel.expect(feel.savePages())
        app.tabBars.buttons.firstMatch.tap()
        let drop = app.buttons["wheel.drop"]
        XCTAssertTrue(drop.waitForExistence(timeout: 10))
        drop.tap()
        sleep(3)
        feel.expect(feel.savePage("Send sheet"))
        app.buttons["picker.send"].tap()
        sleep(4)
        feel.expect(feel.savePage("After a drop"))
        app.buttons["celebration.done"].tap()
        sleep(3)
        // The newer build waits to be asked.
        let ask = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'it go'")).firstMatch
        if ask.exists, ask.isHittable { ask.tap(); sleep(3) }
        feel.expect(feel.savePage("Details"))
    }
}
