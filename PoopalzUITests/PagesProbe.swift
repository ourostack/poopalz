import OuroFeel
import XCTest

/// Throwaway: every page saved to its end, first run included, for Ouro Feel's report of what grew.
@MainActor
final class PagesProbe: XCTestCase {
    private func launch(_ extra: [String]) -> (XCUIApplication, OuroFeel) {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzHighFiveSeconds", "600"] + extra
        app.launch()
        return (app, OuroFeel(app))
    }

    /// Taps `button`, and says which step of the first run it stopped at.
    private func press(_ button: XCUIElement, _ step: String) {
        XCTAssertTrue(button.waitForExistence(timeout: 20), "the first run stopped at: \(step)")
        button.tap()
    }

    /// Made-up address and the app's own fake server, as in FirstDropUITests.
    func testFirstRun() {
        continueAfterFailure = false
        let (app, feel) = launch([])
        XCTAssertTrue(app.buttons["onboarding.start"].waitForExistence(timeout: 20))
        sleep(3)
        feel.expect(feel.savePage("First run 1: Hello"))
        press(app.buttons["onboarding.start"], "start")
        let contact = app.textFields["signin.contact"].firstMatch
        XCTAssertTrue(contact.waitForExistence(timeout: 20))
        sleep(1)
        feel.expect(feel.savePage("First run 2: Sign in"))
        press(contact, "contact")
        contact.typeText("ari@example.com")
        press(app.buttons["signin.send"], "send the code")
        XCTAssertTrue(app.descendants(matching: .any)["signin.sent"].firstMatch.waitForExistence(timeout: 20))
        sleep(1)
        feel.expect(feel.savePage("First run 3: Code"))
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        let name = app.textFields["profile.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 20))
        sleep(1)
        feel.expect(feel.savePage("First run 4: Name"))
        press(name, "name")
        name.typeText("Ari")
        press(app.buttons["profile.suggestion"], "suggested handle")
        let save = app.buttons["profile.save"]
        XCTAssertTrue(save.wait(for: \.isEnabled, toEqual: true, timeout: 20), "the handle was never free")
        save.tap()
        // Older builds ask who invited you first; newer ones have one step about pals.
        let nobody = app.buttons["whoInvited.skip"], solo = app.buttons["duo.solo"]
        for _ in 0..<40 where !nobody.exists && !solo.exists { usleep(500_000) }
        if nobody.exists {
            sleep(1)
            feel.expect(feel.savePage("First run 5: Who invited you"))
            nobody.tap()
        }
        XCTAssertTrue(solo.waitForExistence(timeout: 20))
        sleep(1)
        feel.expect(feel.savePage("First run 6: First pal"))
        press(app.buttons["duo.solo"], "go solo")
        sleep(2)
        let later = app.buttons["onboarding.skipNotify"]
        if later.exists { feel.expect(feel.savePage("First run 7: Notifications")); later.tap() }
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: 20), "the first run never reached the wheel")
    }

    func testPages() {
        continueAfterFailure = true
        let (app, feel) = launch(["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES"])
        feel.expect(feel.savePages())
        // The tabs end on Me, whose settings have a page of their own in newer builds.
        let settings = app.buttons["me.settings"]
        if settings.exists, settings.isHittable { settings.tap(); sleep(2); feel.expect(feel.savePage("Settings")); app.terminate(); app.launch() }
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
        let ask = app.buttons["wheel.howWasIt"]
        if ask.exists, ask.isHittable { ask.tap(); sleep(3) }
        feel.expect(feel.savePage("Details"))
    }
}
