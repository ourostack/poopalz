import XCTest

@MainActor final class ExportTests: XCTestCase {
    private let app = XCUIApplication.fresh()
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    func testSharingBothFiles() {
        continueAfterFailure = false
        app.launch()
        app.open(URL(string: "poopalz-pages://open/export")!)
        see(app.staticTexts["For your doctor"])
        see(app.staticTexts["7 drops, with any Bristol types and things you noticed. Made on this device; you choose where it goes."])
        picture(look)
        for (button, kind) in [("Share PDF", "PDF"), ("Share spreadsheet (CSV)", "CSV")] {
            see(app.buttons[button])
            app.buttons[button].tap()
            let sheet = app.otherElements["ActivityListView"]
            see(sheet)
            see(sheet.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Poopalz gut log'")).firstMatch)
            picture("\(look)-\(kind.lowercased())")
            // Above the sheet, which closes it.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
            XCTAssertTrue(sheet.waitForNonExistence(timeout: 30), "the share sheet stayed")
            XCTAssertFalse(app.staticTexts["That didn’t work. Try again."].exists, "it said the \(kind) failed")
        }
        app.buttons["Back"].tap()
        XCTAssertTrue(app.staticTexts["For your doctor"].waitForNonExistence(timeout: 30), "Back stayed on the page")
    }

    private func see(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 30), "never saw \(element)")
    }

    private func picture(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "export-\(name)"
        picture.lifetime = .keepAlways
        add(picture)
    }
}
