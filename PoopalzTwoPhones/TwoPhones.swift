import OuroHXTesting
import XCTest

/// The whole first run, by two people at once on two iPhones, against the real API on this computer
/// (scripts/walk-api.mjs). Riley signs up and shares a link; Jordan opens it, joins, and Riley hears about it. Riley
/// drops one, Jordan hears and reacts, and Riley hears that too. Where there are pushes, each "hears" is a real one from
/// Apple, with the app closed. On GitHub's Macs no push can come, so there it's what the app shows when you come back.
final class TwoPhones: XCTestCase {
    /// How long to wait for anything on screen. A wait ends as soon as it's met, and GitHub's Macs can be very slow.
    private let patience: TimeInterval = 180
    /// How long to wait for the other phone, which has several of those waits to get through.
    private let turn: TimeInterval = 900
    @MainActor private lazy var app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    @MainActor func testInviter() async throws {
        let phone = try OuroPhone(self)
        try launch(phone)
        try await signUp(phone, as: "Riley")

        // Riley came with no invite, so the app asks. Jordan comes with one and must not be asked.
        try tap(phone, "whoInvited.skip")
        // Sharing the first invite is when Riley is asked, before anyone can join.
        try tap(phone, "invite.share")
        let copy = app.descendants(matching: .any)["Copy"].firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: patience))
        // iOS lists Copy before its sheet can take a tap, and drops one that comes too soon.
        try phone.tap(copy, "Copy", timeout: patience) { copy.waitForNonExistence(timeout: 5) }
        try sayYesToPushes(phone, asked: "Want to know when your pal joins?")
        // Nobody joins until the API can reach this phone, so the push that comes is the one for the join, not a catch-up.
        if phone.getsPushes { _ = try await Self.ask("device", port: XCTUnwrap(phone.backendPort), or: "this phone never registered for pushes") }

        try tap(phone, "duo.solo")
        try openTab(phone, "Pals")
        let mine = app.buttons["pals.myCode"]
        XCTAssertTrue(mine.waitForExistence(timeout: patience))
        let code = try XCTUnwrap(mine.label.split(separator: " ").last.map(String.init))
        phone.shot("invited")
        phone.goHome()
        try phone.post("invite", code)

        try phone.wait(for: "joined", timeout: turn)
        try hear(phone, "Jordan said yes!")
        try openTab(phone, "Feed")
        XCTAssertTrue(app.descendants(matching: .any)["feed.joined"].firstMatch.waitForExistence(timeout: patience))
        phone.shot("jordan-joined")

        try phone.wait(for: "away", timeout: turn)
        try openTab(phone, "Drop")
        try tap(phone, "wheel.drop")
        try tap(phone, "picker.send")
        XCTAssertTrue(app.buttons["celebration.done"].waitForExistence(timeout: patience))
        phone.shot("dropped")
        try tap(phone, "celebration.done")
        phone.goHome()
        try phone.post("dropped")

        try phone.wait(for: "reacted", timeout: turn)
        try hear(phone, "Jordan 🔥 your 💩")
        try openTab(phone, "Feed")
        let fire = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH '🔥 1'")).firstMatch
        XCTAssertTrue(fire.waitForExistence(timeout: patience), "Jordan's reaction isn't in Riley's feed")
        phone.shot("jordan-reacted")
        try phone.post("done")
    }

    @MainActor func testJoiner() async throws {
        let phone = try OuroPhone(self)
        let code = try phone.wait(for: "invite", timeout: turn)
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

        try phone.wait(for: "dropped", timeout: turn)
        try hear(phone, "Riley")
        try openTab(phone, "Feed")
        try tap(phone, "feed.react")
        try tap(phone, "react.Fire")
        XCTAssertTrue(app.buttons["react.Fire"].waitForNonExistence(timeout: patience))
        phone.shot("reacted")
        try phone.post("reacted")
        // Riley's test still needs this one: when either ends, the other stops waiting.
        try phone.wait(for: "done", timeout: turn)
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
        try tap(phone, "onboarding.start")
        try phone.type(email, into: app.textFields["signin.contact"].firstMatch, "signin.contact", timeout: patience)
        try tap(phone, "signin.send")
        let code = app.textFields["signin.code"].firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: patience))
        let digits = try await Self.ask("code?to=\(email)", port: XCTUnwrap(phone.backendPort), or: "no code was emailed to \(email)")
        try phone.focus(code, "signin.code", timeout: patience)
        // The last digit sends it.
        code.typeText(digits)
        try phone.type(name, into: app.textFields["profile.name"].firstMatch, "profile.name", timeout: patience)
        phone.shot("signing-up")
        try tap(phone, "profile.save")
    }

    /// The app's own question, then iOS's.
    @MainActor private func sayYesToPushes(_ phone: OuroPhone, asked question: String) throws {
        let words = app.staticTexts["push.question"]
        XCTAssertTrue(words.waitForExistence(timeout: patience), "never asked about notifications")
        XCTAssertEqual(words.label, question)
        phone.shot("asked")
        try tap(phone, "onboarding.notify")
        try phone.allowNotifications(timeout: patience)
    }

    /// Taps the push and lands in the app. Without pushes, just comes back to the app.
    @MainActor private func hear(_ phone: OuroPhone, _ words: String) throws {
        if phone.getsPushes { try phone.waitForPush(containing: words).tap() } else { app.activate() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: patience), "the app didn't open")
    }

    @MainActor private func tap(_ phone: OuroPhone, _ id: String) throws { try phone.tap(app.buttons[id].firstMatch, id, timeout: patience) }

    @MainActor private func openTab(_ phone: OuroPhone, _ name: String) throws { try phone.tap(app.tabBars.buttons[name], "the \(name) tab", timeout: patience) }

    /// Asks scripts/walk-api.mjs until it has an answer.
    private nonisolated static func ask(_ path: String, port: Int, or problem: String) async throws -> String {
        let address = try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)/\(path)"))
        for _ in 0..<360 {
            let (data, response) = try await URLSession.shared.data(from: address)
            if (response as? HTTPURLResponse)?.statusCode == 200 { return String(decoding: data, as: UTF8.self) }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw XCTestError(.timeoutWhileWaiting, userInfo: [NSLocalizedDescriptionKey: problem])
    }
}
