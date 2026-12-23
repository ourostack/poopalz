import OuroHXTesting
import XCTest

/// The whole first run, by two people at once on two iPhones, against the real API on this computer
/// (scripts/walk-api.mjs). Riley signs up and shares a link; Jordan opens it, joins, and Riley hears about it. Riley
/// drops one, Jordan hears and reacts, and Riley hears that too. Where there are pushes, each "hears" is a real one from
/// Apple, with the app closed. On GitHub's Macs no push can come, so there it's what the app shows when you come back.
final class TwoPhones: XCTestCase {
    /// How long to wait for anything on screen. A wait ends as soon as it's met.
    private let patience: TimeInterval = 60
    @MainActor private lazy var app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    @MainActor func testInviter() async throws {
        let phone = try OuroPhone(self)
        try launch(phone)
        try await signUp(phone, as: "Riley")

        // Riley came with no invite, so the app asks. Jordan comes with one and must not be asked.
        tap("whoInvited.skip")
        // Sharing the first invite is when Riley is asked, before anyone can join.
        tap("invite.share")
        let copy = app.descendants(matching: .any)["Copy"].firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: patience))
        // iOS lists Copy before its sheet can take a tap, and drops one that comes too soon.
        tap(copy, "Copy", until: { copy.waitForNonExistence(timeout: 5) })
        try sayYesToPushes(phone, asked: "Want to know when your pal joins?")
        // Nobody joins until the API can reach this phone, so the push that comes is the one for the join, not a catch-up.
        if phone.getsPushes { _ = try await Self.ask("device", port: XCTUnwrap(phone.backendPort), or: "this phone never registered for pushes") }

        tap("duo.solo")
        openTab("Pals")
        let mine = app.buttons["pals.myCode"]
        XCTAssertTrue(mine.waitForExistence(timeout: patience))
        let code = try XCTUnwrap(mine.label.split(separator: " ").last.map(String.init))
        phone.shot("invited")
        phone.goHome()
        try phone.post("invite", code)

        try phone.wait(for: "joined", timeout: 300)
        try hear(phone, "Jordan said yes!")
        openTab("Feed")
        XCTAssertTrue(app.descendants(matching: .any)["feed.joined"].firstMatch.waitForExistence(timeout: patience))
        phone.shot("jordan-joined")

        try phone.wait(for: "away")
        openTab("Drop")
        tap("wheel.drop")
        tap("picker.send")
        XCTAssertTrue(app.buttons["celebration.done"].waitForExistence(timeout: patience))
        phone.shot("dropped")
        tap("celebration.done")
        phone.goHome()
        try phone.post("dropped")

        try phone.wait(for: "reacted")
        try hear(phone, "Jordan 🔥 your 💩")
        openTab("Feed")
        let fire = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH '🔥 1'")).firstMatch
        XCTAssertTrue(fire.waitForExistence(timeout: patience), "Jordan's reaction isn't in Riley's feed")
        phone.shot("jordan-reacted")
        try phone.post("done")
    }

    @MainActor func testJoiner() async throws {
        let phone = try OuroPhone(self)
        let code = try phone.wait(for: "invite", timeout: 600)
        try launch(phone)
        app.open(try XCTUnwrap(URL(string: "poopalz://p/\(code)")))
        let words = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Riley (@'")).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: patience), "the invite doesn't say who it's from")
        phone.shot("invited-by-riley")
        try await signUp(phone, as: "Jordan")

        let title = app.staticTexts["duo.title"]
        XCTAssertTrue(app.staticTexts["You and Riley are a duo!"].waitForExistence(timeout: patience), "still on \"\(title.exists ? title.label : "no title")\"")
        try phone.post("joined")
        try sayYesToPushes(phone, asked: "Want to know when Riley drops one?")
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        phone.goHome()
        try phone.post("away")

        try phone.wait(for: "dropped", timeout: 300)
        try hear(phone, "Riley")
        openTab("Feed")
        tap("feed.react")
        tap("react.Fire")
        XCTAssertTrue(app.buttons["react.Fire"].waitForNonExistence(timeout: patience))
        phone.shot("reacted")
        try phone.post("reacted")
        // Riley's test still needs this one: when either ends, the other stops waiting.
        try phone.wait(for: "done", timeout: 300)
    }

    // MARK: Steps both take

    @MainActor private func launch(_ phone: OuroPhone) throws {
        let api = try XCTUnwrap(phone.backendPort2)
        app.launchArguments = ["-PoopalzAPIBase", "http://127.0.0.1:\(api)", "-PoopalzReset", "YES"]
        app.launch()
    }

    /// Hello, a code by email, then a name.
    @MainActor private func signUp(_ phone: OuroPhone, as name: String) async throws {
        let email = "\(name.lowercased())@example.com"
        tap("onboarding.start")
        type(email, into: "signin.contact")
        tap("signin.send")
        let code = app.textFields["signin.code"].firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: patience))
        let digits = try await Self.ask("code?to=\(email)", port: XCTUnwrap(phone.backendPort), or: "no code was emailed to \(email)")
        focus(code, "signin.code")
        // The last digit sends it.
        code.typeText(digits)
        type(name, into: "profile.name")
        phone.shot("signing-up")
        tap("profile.save")
    }

    /// The app's own question, then iOS's.
    @MainActor private func sayYesToPushes(_ phone: OuroPhone, asked question: String) throws {
        let words = app.staticTexts["push.question"]
        XCTAssertTrue(words.waitForExistence(timeout: patience), "never asked about notifications")
        XCTAssertEqual(words.label, question)
        phone.shot("asked")
        tap("onboarding.notify")
        try phone.allowNotifications()
    }

    /// Taps the push and lands in the app. Without pushes, just comes back to the app.
    @MainActor private func hear(_ phone: OuroPhone, _ words: String) throws {
        if phone.getsPushes { try phone.waitForPush(containing: words).tap() } else { app.activate() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: patience), "the app didn't open")
    }

    @MainActor private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id].firstMatch
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND isEnabled == true"), object: button)
        XCTAssertEqual(XCTWaiter().wait(for: [ready], timeout: patience), .completed, "\(id) never came up", file: file, line: line)
        settle(button, id, file: file, line: line)
        button.tap()
    }

    /// Taps until it has worked. For what can miss a tap even when it's still.
    @MainActor private func tap(_ element: XCUIElement, _ name: String, until worked: () -> Bool, file: StaticString = #filePath, line: UInt = #line) {
        let end = Date.now + patience
        repeat {
            settle(element, name, file: file, line: line)
            element.tap()
            if worked() { return }
        } while .now < end
        XCTFail("\(name) never took a tap", file: file, line: line)
    }

    @MainActor private func focus(_ field: XCUIElement, _ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let focused = NSPredicate(format: "hasKeyboardFocus == true")
        tap(field, id, until: { XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: focused, object: field)], timeout: 5) == .completed }, file: file, line: line)
    }

    /// Waits for something to stop moving. A tap on a screen still sliding in lands where the thing was, not where it is.
    @MainActor private func settle(_ element: XCUIElement, _ name: String, file: StaticString, line: UInt) {
        let end = Date.now + patience
        var last = CGRect.null
        while .now < end {
            let now = element.exists && element.isHittable ? element.frame : .null
            if !now.isNull, now == last { return }
            last = now
            RunLoop.current.run(until: .now + 0.5)
        }
        XCTFail("\(name) never held still to be tapped", file: file, line: line)
    }

    @MainActor private func type(_ text: String, into id: String, file: StaticString = #filePath, line: UInt = #line) {
        let field = app.textFields[id].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: patience), "\(id) never came up", file: file, line: line)
        focus(field, id, file: file, line: line)
        field.typeText(text)
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", text), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [typed], timeout: patience), .completed, "\"\(text)\" never reached \(id)", file: file, line: line)
    }

    @MainActor private func openTab(_ name: String) {
        let tab = app.tabBars.buttons[name]
        XCTAssertTrue(tab.waitForExistence(timeout: patience), "no \(name) tab")
        settle(tab, "the \(name) tab", file: #filePath, line: #line)
        tab.tap()
    }

    /// Asks scripts/walk-api.mjs until it has an answer.
    private nonisolated static func ask(_ path: String, port: Int, or problem: String) async throws -> String {
        let address = try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)/\(path)"))
        for _ in 0..<60 {
            let (data, response) = try await URLSession.shared.data(from: address)
            if (response as? HTTPURLResponse)?.statusCode == 200 { return String(decoding: data, as: UTF8.self) }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw XCTestError(.timeoutWhileWaiting, userInfo: [NSLocalizedDescriptionKey: problem])
    }
}
