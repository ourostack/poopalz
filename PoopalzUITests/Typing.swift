import XCTest

extension XCTestCase {
    /// How long to wait for anything. A wait ends as soon as it's met, and GitHub's Macs can be very slow: screens that
    /// came up in the end have taken 27 seconds.
    var patience: TimeInterval { 180 }

    /// Waits until something has stayed in one place for half a second. A snapshot that can't be read counts as moving.
    @discardableResult
    func waitUntilStill(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) -> CGRect {
        let end = Date(timeIntervalSinceNow: patience)
        var last: CGRect?
        repeat {
            let now = MainActor.assumeIsolated { (try? element.snapshot())?.frame }
            if let now, !now.isEmpty, now == last { return now }
            last = now
            usleep(500_000)
        } while Date() < end
        XCTFail("\(element) never stopped moving", file: file, line: line)
        return last ?? .zero
    }

    /// Presses Send once it's in its place.
    func pressSend(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        sendInItsPlace(in: app, file: file, line: line).tap()
    }

    /// Send, once it's below the wheel's middle and stays put. While the app opens it can be read too high up, and a tap
    /// there pokes the poo in the middle and sends nothing. On a slow Mac it can stay there long enough to look still.
    func sendInItsPlace(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let send = app.buttons["wheel.drop"].firstMatch, wheel = app.otherElements["wheel"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: patience), "the wheel didn't open", file: file, line: line)
        let end = Date(timeIntervalSinceNow: patience)
        while true {
            let (sends, turns) = MainActor.assumeIsolated { ((try? send.snapshot())?.frame, (try? wheel.snapshot())?.frame) }
            if let sends, let turns, sends.midY > turns.midY + 1 { break }
            guard Date() < end else { XCTFail("Send never got below the wheel's middle", file: file, line: line); break }
            usleep(500_000)
        }
        waitUntilStill(send, file: file, line: line)
        return send
    }

    /// Opens a tab and waits until it's selected. A test of one tab's screen launches on it instead (`-PoopalzTab`).
    func openTab(_ name: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        guard let tab = onlyTab(name, in: app, where: { $0.isHittable }) else {
            return XCTFail("no one \(name) tab that can be tapped (\(tabs(name, in: app).count) in the tree)", file: file, line: line)
        }
        tab.tap()
        if onlyTab(name, in: app, where: { $0.isSelected }) == nil {
            XCTFail("the \(name) tab didn't open (\(tabs(name, in: app).count) in the tree)", file: file, line: line)
        }
    }

    /// The tab, once it's listed once and `met`. iOS's tab bar can list each tab twice for a moment (#824), and a tap or a
    /// question for "the" tab fails then. Nil if it's still there twice at the end, because VoiceOver would read it twice too.
    func onlyTab(_ name: String, in app: XCUIApplication, where met: (XCUIElement) -> Bool) -> XCUIElement? {
        let end = Date(timeIntervalSinceNow: patience)
        repeat {
            let found = tabs(name, in: app).allElementsBoundByIndex
            if found.count == 1, found[0].exists, met(found[0]) { return found[0] }
            usleep(250_000)
        } while Date() < end
        return nil
    }

    private func tabs(_ name: String, in app: XCUIApplication) -> XCUIElementQuery {
        app.tabBars.buttons.matching(NSPredicate(format: "label == %@", name))
    }

    /// From Me, scrolling to the row if it's further down.
    @MainActor func openTheIdeaBoard(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let row = app.buttons["me.ideas"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: patience), "Me has no \"Got an idea?\"", file: file, line: line)
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        waitUntilStill(row, file: file, line: line)
        row.tap()
    }

    /// Types, then waits for the field to have it: on a slow runner the next tap can beat the last letters, or all of them.
    /// Two minutes, because the letters wait for iOS's keyboard process: a simulator once took 49 seconds to restart it.
    func type(_ text: String, into field: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        field.typeText(text)
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", text), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [typed], timeout: 120), .completed, "\"\(text)\" never reached the field", file: file, line: line)
    }

    /// Touches a switch, then waits for the question it brings. It holds for 0.2 seconds because iOS's switch often ignores a
    /// touch the app sees last 60 ms or less. `tap()` lasts about 70, and on a busy Mac the app can hear of its start 40 late (#387).
    /// It touches once: a second touch could hide a freeze, or land on a question that had only just come.
    func flip(_ toggle: XCUIElement, in app: XCUIApplication, toBring question: XCUIElement, _ missing: String, file: StaticString = #filePath, line: UInt = #line) {
        func fail(_ what: String) {
            guard MainActor.assumeIsolated({ (try? app.snapshot()) != nil }) else { return XCTFail("\(what), and the app isn't answering", file: file, line: line) }
            let value = toggle.exists ? toggle.value as? String ?? "nothing" : "nothing, because it's gone"
            XCTFail("\(what). The app is answering, and the switch says \(value)", file: file, line: line)
        }
        let reachable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: toggle)
        guard XCTWaiter().wait(for: [reachable], timeout: patience) == .completed else { return fail("The switch can't be touched") }
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).press(forDuration: 0.2)
        if !question.waitForExistence(timeout: patience) { fail(missing) }
    }
}
