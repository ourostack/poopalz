import OuroFeel
import XCTest

/// Throwaway: does Ouro Feel's way-out check fail on the send sheet that had none?
@MainActor
final class WayOutProbe: XCTestCase {
    func testSheets() {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzHighFiveSeconds", "600",
                               "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES"]
        app.launch()
        let feel = OuroFeel(app)
        func look(_ name: String) {
            let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
            for line in app.debugDescription.split(separator: "\n") where line.contains("PopoverDismissRegion") || line.contains("Grabber") {
                print("WAYOUT-TREE \(name):\(line)")
            }
            print("WAYOUT \(name): \(feel.sheetShowsAWayOut())".replacingOccurrences(of: "\n", with: " | "))
        }
        let drop = app.buttons["wheel.drop"]
        XCTAssertTrue(drop.waitForExistence(timeout: 30))
        look("no sheet")
        drop.tap()
        sleep(3)
        look("send sheet")
        app.buttons["picker.send"].tap()
        sleep(4)
        look("after a drop")
        app.buttons["celebration.done"].tap()
        sleep(3)
        let ask = app.buttons["wheel.howWasIt"]
        if ask.exists, ask.isHittable { ask.tap(); sleep(3) }
        look("details")
    }
}
