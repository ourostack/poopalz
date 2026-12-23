import OuroFeel
import XCTest

/// Ouro Feel on every main screen, on every pull request, so before every TestFlight build. Each test runs one check on
/// every screen; to add a screen, add it to `screens`.
@MainActor
final class FeelUITests: XCTestCase {
    /// What `-PoopalzTab` opens, and what shows once it has.
    private static let screens = [("wheel", "wheel.drop"), ("feed", "feed.react"), ("pals", "pals.addButton"), ("me", "me.count")]

    private func onEveryScreen(except skipped: String? = nil, picture: Bool = false, _ check: (OuroFeel) -> Void) {
        continueAfterFailure = true
        for (tab, landmark) in Self.screens where tab != skipped {
            XCTContext.runActivity(named: tab) { _ in
                let app = XCUIApplication()
                app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES",
                                       "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES", "-PoopalzTab", tab]
                app.launch()
                XCTAssertTrue(app.descendants(matching: .any)[landmark].firstMatch.waitForExistence(timeout: 45), "\(tab) didn't open")
                // By name alone: on the iPhone Duo's cover the tabs are plain buttons, with no tab bar around them.
                XCTAssertTrue(app.buttons["Me"].firstMatch.waitForExistence(timeout: 10), "\(tab) has no tabs")
                if picture {
                    let shot = XCTAttachment(screenshot: app.screenshot())
                    shot.name = "phone-\(tab)"
                    shot.lifetime = .keepAlways
                    add(shot)
                }
                check(OuroFeel(app))
            }
        }
    }

    func testEverythingSitsInsideTheWindow() { onEveryScreen { $0.expect($0.insideWindow(poses: [.portrait])) } }
    /// Not the wheel: a drag across it turns it, which is what it is for. Its width is `insideWindow`'s to judge.
    func testNothingPansSideways() { onEveryScreen(except: "wheel") { $0.expect($0.viewportHolds(poses: [.portrait])) } }
    /// Nothing sits under the clock, the tabs or a floating button, on any iPhone (Ari's phone, 2026-12-22). An
    /// iPhone Duo starts shut, so feel-duo.yml runs this on its cover; the Duo tour checks the cover again after folding.
    func testContentKeepsClearOfTheChrome() { onEveryScreen(picture: true) { $0.expect($0.clearOfChrome()) } }
    func testWordsAreWhole() { onEveryScreen { $0.expect($0.wordsAreWhole()) } }
    func testEveryTargetIsBigEnough() { onEveryScreen { $0.expect($0.targetsBigEnough(poses: [.portrait])) } }
    /// Watches once the app has finished fading in from launch, which a slow simulator can stretch (CI run 51278071219). A
    /// screen that never settles is watched all the same, and fails.
    func testNothingMovesAtRest() {
        onEveryScreen { feel in
            var tries = 0
            while tries < 5, !feel.stillWhileIdle(for: 1, poses: [.portrait]).passed { tries += 1 }
            feel.expect(feel.stillWhileIdle(poses: [.portrait]))
        }
    }
}
