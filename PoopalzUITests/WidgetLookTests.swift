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
        print("LOOK: nothing to tap for \(labels)")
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

    @MainActor func test1Small() {
        install()
        openGallery(); addWidget()
        proof("home-small")
    }

    @MainActor func test2Medium() {
        install()
        openGallery()
        board.swipeLeft(); sleep(2)
        proof("gallery-medium")
        addWidget()
        proof("home-medium")
    }

    @MainActor func test3ControlCentre() {
        install()
        XCUIDevice.shared.press(.home); sleep(2)
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.005))
            .press(forDuration: 0.1, thenDragTo: board.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.6)))
        sleep(3); proof("control-centre")
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.93)).press(forDuration: 2.5); sleep(2)
        proof("control-centre-editing")
        tap(["Add a Control"]); sleep(2)
        let search = board.searchFields.firstMatch
        if search.waitForExistence(timeout: 15) { search.tap(); sleep(1); search.typeText("Poopalz"); sleep(3) }
        proof("control-gallery")
        tap(["Drop One"]); proof("control-added")
    }

    @MainActor func test4LockScreen() {
        install()
        XCUIDevice.shared.press(.home); sleep(1)
        let lock = NSSelectorFromString("pressLockButton")
        if XCUIDevice.shared.responds(to: lock) {
            XCUIDevice.shared.perform(lock); sleep(2); XCUIDevice.shared.press(.home); sleep(2)
        }
        proof("lock")
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).press(forDuration: 2.5); sleep(3)
        proof("lock-editing")
        tap(["Customize"]); sleep(2); proof("lock-customise")
        tap(["Lock Screen"], wait: 8); sleep(2); proof("lock-customise-2")
        tap(["Add Widgets", "ADD WIDGETS"], wait: 8); sleep(2); proof("lock-widgets")
        tap(["Poopalz"], wait: 10); sleep(2); proof("lock-widgets-poopalz")
        tap(["Drop One"], wait: 10); sleep(2); proof("lock-widget-added")
    }
}
