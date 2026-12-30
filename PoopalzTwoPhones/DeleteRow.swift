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
        if rowsSlide { slide(row, in: app, to: 0.55) } else { row.press(forDuration: 1.2) }
        let delete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: patience), "the row has no Delete", file: file, line: line)
        return delete
    }

    /// From near the right-hand edge of the window to `end`, as a share of its width.
    @MainActor func slide(_ row: XCUIElement, in app: XCUIApplication, to end: Double) {
        let (window, y) = (app.windows.firstMatch, row.frame.midY)
        func at(_ x: Double) -> XCUICoordinate {
            window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: window.frame.width * x, dy: y - window.frame.minY))
        }
        at(0.85).press(forDuration: 0.05, thenDragTo: at(end), withVelocity: .slow, thenHoldForDuration: 0.1)
    }
}
