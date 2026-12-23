import XCTest

/// Throwaway: puts the widget and the control on a real home screen, lock screen and Control Centre, with pictures.
final class WidgetLookTests: XCTestCase {
    @MainActor private var board: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    @MainActor private func proof(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
        let tree = XCTAttachment(string: board.debugDescription)
        tree.name = name + "-tree"; tree.lifetime = .keepAlways; add(tree)
    }

    @discardableResult
    @MainActor private func tap(_ labels: [String], wait: TimeInterval = 20) -> Bool {
        let named = board.descendants(matching: .any).matching(NSPredicate(format: "label IN %@ OR identifier IN %@", labels, labels))
        let end = Date(timeIntervalSinceNow: wait)
        repeat {
            if let hit = named.allElementsBoundByIndex.first(where: { $0.exists && $0.isHittable }) { hit.tap(); sleep(2); return true }
            usleep(400_000)
        } while Date() < end
        XCTFail("LOOK: nothing to tap for \(labels)")
        return false
    }

    @MainActor private func install() {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES"]
        app.launch(); sleep(3); app.terminate()
    }

    @MainActor private func openGallery() {
        XCUIDevice.shared.press(.home); sleep(2)
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2.5); sleep(2)
        proof("home-editing")
        tap(["Edit"]); tap(["Add Widget"]); sleep(3)
        proof("gallery")
        let search = board.searchFields.firstMatch
        if search.waitForExistence(timeout: 20) { search.tap(); sleep(1); search.typeText("Poopalz"); sleep(3) }
        proof("gallery-search")
        let row = board.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Poopalz' AND elementType != 49 AND elementType != 45"))
        if let hit = row.allElementsBoundByIndex.last(where: { $0.exists && $0.isHittable }) { hit.tap(); sleep(3) }
        proof("gallery-poopalz")
    }

    @MainActor private func addWidget() {
        let add = board.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'"))
        if let hit = add.allElementsBoundByIndex.last(where: { $0.exists && $0.isHittable }) { hit.tap(); sleep(3) }
        tap(["Done"], wait: 8)
        XCUIDevice.shared.press(.home); sleep(4)
    }

    override func setUp() {
        continueAfterFailure = true
    }

    /// The app open on Pals and sent to the background, so a tap that works lands somewhere else.
    @MainActor private func openOnPals() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "pals"]
        app.launch(); _ = app.buttons["pals.addButton"].firstMatch.waitForExistence(timeout: 45)
        XCUIDevice.shared.press(.home); sleep(3)
        // Home goes back to the page the app's icon is on; a second press goes to the first page.
        XCUIDevice.shared.press(.home); sleep(3)
        return app
    }

    @MainActor func test1Medium() {
        install(); openGallery(); board.swipeLeft(); sleep(2); addWidget()
        proof("home-medium")
        let app = openOnPals()
        tap(["Pick #coffee"]); sleep(3)
        XCTAssertTrue(app.buttons["picker.all"].firstMatch.waitForExistence(timeout: 30), "coffee should open the picker")
        proof("tapped-coffee")
        XCUIDevice.shared.press(.home); sleep(2); XCUIDevice.shared.press(.home); sleep(2)
        openGallery(); addWidget(); proof("home-both")
        _ = openOnPals()
        tap(["Drop one"]); sleep(3)
        XCTAssertTrue(app.tabBars.buttons["Drop"].isSelected, "the pal should open the wheel")
        proof("tapped-pal")
    }

    @MainActor func test2Appearances() {
        for style in ["Dark", "Tinted", "Clear"] {
            for _ in 0..<3 {
                XCUIDevice.shared.press(.home); sleep(2); XCUIDevice.shared.press(.home); sleep(2)
                board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78)).press(forDuration: 2.5); sleep(2)
                if board.buttons["Edit"].exists { break }
            }
            tap(["Edit"]); tap(["Customize"]); sleep(3)
            tap([style]); sleep(3); proof("customise-\(style)")
            XCUIDevice.shared.press(.home); sleep(2); XCUIDevice.shared.press(.home); sleep(3)
            proof("home-\(style)")
        }
    }

    @MainActor func test5AppInDark() {
        XCUIDevice.shared.appearance = .dark
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES"]
        app.launch(); sleep(6); proof("dark-first-run")
        app.terminate()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "pals"]
        app.launch(); sleep(6); proof("dark-pals")
        XCUIDevice.shared.appearance = .light
    }

    @MainActor func test3Control() {
        XCUIDevice.shared.press(.home); sleep(2)
        let top = board.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.005)), low = board.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.6))
        top.press(forDuration: 0.1, thenDragTo: low); sleep(3)
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.93)).press(forDuration: 2.5); sleep(2)
        tap(["Add a Control"]); sleep(2)
        let search = board.searchFields.firstMatch
        if search.waitForExistence(timeout: 15) { search.tap(); sleep(1); search.typeText("Poopalz"); sleep(3) }
        tap(["Drop One"]); proof("control-added")
        XCUIDevice.shared.press(.home); sleep(2)
        let app = openOnPals()
        top.press(forDuration: 0.1, thenDragTo: low); sleep(3); proof("control-ready")
        tap(["Drop One"]); sleep(5)
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "the control should open the app")
        XCTAssertTrue(app.tabBars.buttons["Drop"].isSelected, "the control should open the wheel")
        proof("control-tapped")
    }

    @MainActor func test4LockScreen() {
        let lock = NSSelectorFromString("pressLockButton")
        XCUIDevice.shared.press(.home); sleep(1)
        if XCUIDevice.shared.responds(to: lock) { XCUIDevice.shared.perform(lock); sleep(2); XCUIDevice.shared.press(.home); sleep(2) }
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).press(forDuration: 2.5); sleep(3)
        tap(["Customize"], wait: 8); sleep(2)
        let poster = XCUIApplication(bundleIdentifier: "com.apple.PosterBoard")
        for (n, place) in [(poster, CGVector(dx: 0.5, dy: 0.788)), (board, CGVector(dx: 0.3, dy: 0.80)), (board, CGVector(dx: 0.5, dy: 0.775))] {
            n.coordinate(withNormalizedOffset: place).press(forDuration: 0.15); sleep(4)
            if !board.buttons["grouped-widgets-reticle-view"].isHittable, board.descendants(matching: .any)["Poopalz"].firstMatch.exists { break }
        }
        proof("lock-widgets")
        for _ in 0..<4 where !board.descendants(matching: .any).matching(NSPredicate(format: "label == 'Poopalz'")).allElementsBoundByIndex.contains(where: { $0.isHittable }) {
            board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).press(forDuration: 0.05, thenDragTo: board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))); sleep(1)
        }
        proof("lock-widgets-list")
        tap(["Poopalz"], wait: 10); sleep(2); proof("lock-widgets-poopalz")
        tap(["Drop One", "Drop one"], wait: 10); sleep(2); proof("lock-widget-added")
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap(); sleep(2)
        tap(["editing-done"], wait: 8); sleep(3); proof("lock-done")
    }
}
