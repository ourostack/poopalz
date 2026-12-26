import XCTest

/// Taps each sheet's X where it is on the glass, and says what happened. It judges nothing: a person watches the films.
@MainActor
final class CloseCheck: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES",
                               "-PoopalzSeedPals", "YES", "-PoopalzCrowd", "5"]
        app.launch()
        return app
    }

    private func keep(_ name: String) -> Data {
        let shot = XCUIScreen.main.screenshot(), kept = XCTAttachment(screenshot: shot)
        kept.name = name
        kept.lifetime = .keepAlways
        add(kept)
        return shot.pngRepresentation
    }

    /// Taps the middle, the middle again if nothing on the screen changed (a tap can get lost), then the X's lower edge.
    private func tapTheX(_ app: XCUIApplication, _ id: String, _ name: String) {
        let close = app.buttons[id].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: patience))
        sleep(4)
        let at = close.frame
        print("[close-check] \(name): X at \(at), window \(app.windows.firstMatch.frame), hittable \(close.isHittable)")
        var before = keep("\(name)-0-before")
        for (go, y) in [at.midY, at.midY, at.maxY - 5].enumerated() {
            print("[close-check] \(name): at \(Int(Date().timeIntervalSince1970)) tap \(go + 1) on \(at.midX), \(y)")
            // A finger at that point of the screen, whatever lies there: not the button's own tap.
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: at.midX - app.frame.minX, dy: y - app.frame.minY)).tap()
            sleep(3)
            let after = keep("\(name)-\(go + 1)-after")
            print("[close-check] \(name): after tap \(go + 1) the sheet is still there \(close.exists), the screen changed \(after != before)")
            if after != before || !close.exists { break }
            before = after
        }
        sleep(3)
    }

    /// Drags down from the sheet's top, as a person puts a sheet away.
    private func swipeDown(_ app: XCUIApplication, _ id: String, _ name: String) {
        let close = app.buttons[id].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: patience))
        sleep(4)
        var before = keep("\(name)-0-before")
        let page = app.windows.firstMatch.frame, top = app.coordinate(withNormalizedOffset: .zero)
        for go in 1...2 {
            print("[close-check] \(name): swipe \(go) from (\(page.width * 0.4), 34) down \(page.height * 0.7)")
            top.withOffset(CGVector(dx: page.width * 0.4, dy: 34))
                .press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: page.width * 0.4, dy: 34 + page.height * 0.7)))
            sleep(3)
            let after = keep("\(name)-\(go)-after")
            print("[close-check] \(name): after swipe \(go) the sheet is still there \(close.exists), the screen changed \(after != before)")
            if after != before || !close.exists { break }
            before = after
        }
        sleep(3)
    }

    private func openPicker() -> XCUIApplication {
        let app = launch()
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        app.buttons["wheel.drop"].tap()
        return app
    }

    private func openDrawing() -> XCUIApplication {
        let app = launch()
        for id in ["wheel.drop", "picker.send", "play.react", "react.draw"] {
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: patience), id)
            app.buttons[id].tap()
        }
        return app
    }

    func testPicker() { tapTheX(openPicker(), "picker.close", "picker") }
    func testDrawing() { tapTheX(openDrawing(), "draw.close", "drawing") }
    func testPickerSwipe() { swipeDown(openPicker(), "picker.close", "picker-swipe") }
    func testDrawingSwipe() { swipeDown(openDrawing(), "draw.close", "drawing-swipe") }
}
