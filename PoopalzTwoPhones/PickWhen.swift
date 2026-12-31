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
        // It opens on the month of the day in the field, which isn't this month just after midnight on the 1st.
        if !calendar.isDate(day, equalTo: .now, toGranularity: .month), !picked.waitForExistence(timeout: 2) { before.tap() }
        XCTAssertTrue(picked.waitForExistence(timeout: patience), "the calendar has no \(words)", file: file, line: line)
        picked.tap()
        if let shot {
            let proof = XCTAttachment(screenshot: app.screenshot())
            (proof.name, proof.lifetime) = (shot, .keepAlways)
            add(proof)
        }
        // Beside it, on the field's own label. A tap on the clock above a sheet shuts it on some phones and does nothing on others.
        let beside = field.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 20, dy: -14))
        for _ in 0..<3 where before.exists {
            beside.tap()
            if before.waitForNonExistence(timeout: 10) { break }
        }
        XCTAssertTrue(before.waitForNonExistence(timeout: patience), "the calendar didn't shut", file: file, line: line)
    }
}
