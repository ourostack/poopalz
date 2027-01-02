import XCTest

@MainActor final class YourReviewTests: XCTestCase {
    private let app = XCUIApplication.fresh()
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testGoingThroughTheCards() {
        continueAfterFailure = false
        // The link starts it. It starts again for sharing, and a third quick start can be refused.
        app.open(URL(string: "poopalz-pages://open/review")!)
        see(app.staticTexts["Your 2026"])
        var card = shows("42 poos")
        XCTAssertTrue(app.buttons["Share this one"].exists)
        picture(look)
        for title in ["Stanky", "8:00\u{00A0}AM", "9 days running"] {
            card.swipeLeft()
            card = shows(title)
        }
        card.swipeLeft()
        see(app.staticTexts["3 places"])
        see(app.descendants(matching: .any)["9 here"].firstMatch)
        see(app.descendants(matching: .any)["This one stays private."].firstMatch)
        XCTAssertFalse(app.buttons["Share this one"].exists, "where you went can be shared")
        picture("\(look)-places")
        // It closes to first run, whose text field waits for ouro-ui-apple#949, so nothing shows that yet.
        press("Close")

        // Last, because Apple's share sheet has a Close of its own.
        app.open(URL(string: "poopalz-pages://open/review")!)
        _ = shows("42 poos")
        press("Share this one")
        see(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'ActivityListView' OR label == 'Copy'")).firstMatch)
        picture("\(look)-sharing")
    }

    /// The card beside the one on the screen is there too, so it has to be in reach.
    private func shows(_ title: String) -> XCUIElement {
        let card = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "\(title), ")).firstMatch
        see(card)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: card)], timeout: 10), .completed, "\(title) never came")
        return card
    }

    private func see(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 30), "never saw \(element)")
    }

    private func press(_ label: String) {
        see(app.buttons[label])
        app.buttons[label].tap()
    }

    private func picture(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "yourreview-\(name)"
        picture.lifetime = .keepAlways
        add(picture)
    }
}
