import OuroHXTesting
import XCTest

/// Drop on the cover screen of an iPhone Duo that is folded shut.
@MainActor final class CoverTests: XCTestCase {
    private let app = XCUIApplication.fresh()

    func testTheNewestDropShowsWhileItsShut() throws {
        continueAfterFailure = false
        let hinge = try OuroDuoHinge()
        try hinge.set(.closed)
        app.open(URL(string: "poopalz-pages://open/drop")!)
        let newest = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Felix dropped a stanky one'")).firstMatch
        let wheel = app.descendants(matching: .any)["Poo wheel"].firstMatch
        XCTAssertTrue(newest.waitForExistence(timeout: 30), "the newest drop isn't there")
        try hinge.shot("drop-shut")
        // All of it, before anybody scrolls.
        let screen = app.windows.firstMatch.frame
        XCTAssertTrue(screen.contains(wheel.frame), "the wheel \(wheel.frame) doesn't fit in \(screen)")
        XCTAssertTrue(screen.contains(newest.frame) && newest.isHittable, "the line \(newest.frame) doesn't fit in \(screen)")
        XCTAssertGreaterThanOrEqual(newest.frame.minY, wheel.frame.maxY)

        try hinge.set(.open)
        app.activate()
        XCTAssertTrue(newest.waitForNonExistence(timeout: 30), "it still shows on an open Duo")
        XCTAssertTrue(wheel.exists)
        try hinge.shot("drop-open")

        try hinge.set(.closed)
        app.activate()
        XCTAssertTrue(newest.waitForExistence(timeout: 30), "it doesn't come back")
        newest.tap()
        XCTAssertTrue(app.staticTexts["“Open a window. Open them all.”"].waitForExistence(timeout: 30), "the feed doesn't show")
        try hinge.shot("feed-shut")
    }
}
