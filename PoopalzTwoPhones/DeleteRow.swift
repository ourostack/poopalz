import XCTest

extension XCTestCase {
    /// Only an app built with Xcode 27, on iOS 27, slides its rows. `SlideToDelete.isInMenu` in the app is the other way round.
    var rowsSlide: Bool {
        #if compiler(>=6.4)
        if #available(iOS 27, *) { return true }
        #endif
        return false
    }

    /// Slides a row to its red Delete, or presses and holds for it before iOS 27. PoopalzUITests uses this file too.
    @MainActor func showDelete(on row: XCUIElement, in app: XCUIApplication, patience: TimeInterval, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        if rowsSlide { slide(row) } else { row.press(forDuration: 1.2) }
        let delete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: patience), "the row has no Delete", file: file, line: line)
        return delete
    }

    /// Starts right of the row's middle, so it stays on the row's own page of an open iPhone Duo.
    @MainActor func slide(_ row: XCUIElement, allTheWay: Bool = false) {
        let from = row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 120, dy: 0))
        let far = allTheWay ? row.frame.width / 2 + 110 : 150
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: -far, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.1)
    }
}
