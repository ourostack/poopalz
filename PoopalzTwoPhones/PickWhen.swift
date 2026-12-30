import XCTest

extension XCTestCase {
    /// Picks another day in a day-and-time field, as a person would: its day opens a calendar, and a tap beside that shuts it.
    /// PoopalzUITests uses this file too.
    @MainActor func pick(daysAgo: Int, in field: XCUIElement, of app: XCUIApplication, patience: TimeInterval, _ shot: String? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: .now)!
        XCTAssertTrue(field.waitForExistence(timeout: patience), "there's no day to pick", file: file, line: line)
        field.buttons.firstMatch.tap()
        let words = day.formatted(.dateTime.month(.wide).day().locale(Locale(identifier: "en_US")))
        // "Friday, December 25", and today's has "Today, " in front. Not the field's own button, which has a year.
        let picked = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", ", " + words)).firstMatch
        let before = app.buttons["Previous Month"].firstMatch
        XCTAssertTrue(before.waitForExistence(timeout: patience), "the calendar didn't open", file: file, line: line)
        if !calendar.isDate(day, equalTo: .now, toGranularity: .month) { before.tap() }
        XCTAssertTrue(picked.waitForExistence(timeout: patience), "the calendar has no \(words)", file: file, line: line)
        picked.tap()
        if let shot {
            let proof = XCTAttachment(screenshot: app.screenshot())
            (proof.name, proof.lifetime) = (shot, .keepAlways)
            add(proof)
        }
        // Below the field and above the calendar's foot there's always the page behind it.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.04)).tap()
        XCTAssertTrue(before.waitForNonExistence(timeout: patience), "the calendar didn't shut", file: file, line: line)
    }
}
