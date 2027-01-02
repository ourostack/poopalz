import OuroHXTesting
import XCTest

/// The whole first run, by two people at once on two iPhones, against the real API on this computer
/// (scripts/walk-api.mjs). Riley signs up and shares a link; Jordan opens it, joins, and Riley hears about it. Riley
/// drops one, and Jordan hears and comes to mess about in Riley's loo until they've both flushed. Then Jordan reacts, and Riley
/// hears that too, sends the same line again, and deletes the first. Where there are pushes, each "hears" is a real one from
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
        // Riley never taps the newest: Jordan's own poo would open the loo Jordan has left.
        try launch(phone, tapsNewest: false)
        try await signUp(phone, as: "Riley")

        try tap(phone, "duo.another")
        // Sharing the first invite is when Riley is asked, before anyone can join.
        try tap(phone, "invite.share")
        copyFromTheShareSheet(app, patience: patience)
        try sayYesToPushes(phone, asked: "Want to know when your pal joins?")
        // Nobody joins until the API can reach this phone, so the push that comes is the one for the join, not a catch-up.
        if phone.getsPushes { _ = try await Self.ask("device", port: XCTUnwrap(phone.backendPort), or: "this phone never registered for pushes") }

        try goSolo(phone)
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
        await record(phone, "start")
        let line = app.buttons["line.text"]
        XCTAssertTrue(line.waitForExistence(timeout: patience))
        let picked = line.label
        try tap(phone, "wheel.drop")
        XCTAssertTrue(app.buttons["celebration.done"].waitForExistence(timeout: patience))
        phone.shot("dropped")
        // On your own there's already something to do.
        try chuck(at: 0.3, 0.3)
        try phone.post("dropped")
        try await messAbout(phone)
        phone.goHome()
        try phone.post("left")

        try phone.wait(for: "reacted", timeout: turn)
        try hear(phone, "Jordan 🔥 your 💩")
        try openTab(phone, "Feed")
        let fire = app.descendants(matching: .any).matching(NSPredicate(format: "label == '🔥 from Jordan'")).firstMatch
        XCTAssertTrue(fire.waitForExistence(timeout: patience), "Riley's feed doesn't say Jordan reacted")
        phone.shot("jordan-reacted")

        // The same line again. The card offers another first, and 🎲 gets back to it.
        try openTab(phone, "Drop")
        XCTAssertTrue(line.waitForExistence(timeout: patience))
        XCTAssertNotEqual(line.label, picked, "the card offers what Riley just sent")
        for _ in 0..<10 where line.label != picked {
            let before = line.label
            try tap(phone, "line.another")
            let rolled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", before), object: line)
            XCTAssertEqual(XCTWaiter().wait(for: [rolled], timeout: patience), .completed, "🎲 did nothing")
        }
        XCTAssertEqual(line.label, picked, "🎲 never came back round to it")
        phone.shot("same-line-again")
        try tap(phone, "wheel.drop")
        try tap(phone, "celebration.done")
        XCTAssertTrue(app.buttons["play.area"].waitForNonExistence(timeout: patience))
        try openTab(phone, "Feed")
        try saysTwice(picked)
        phone.shot("both-say-it")
        try phone.post("sent-again", picked)
        try phone.wait(for: "read-both", timeout: turn)

        // Riley deletes the one Jordan reacted to, from The Toilet. It's the lowest of Riley's.
        let own = app.staticTexts.matching(NSPredicate(format: "identifier == 'feed.name' AND label ==[c] 'You'"))
        XCTAssertTrue(fire.waitForExistence(timeout: patience))
        showDelete(on: own.element(boundBy: own.count - 1), in: app, patience: patience).tap()
        phone.shot("delete-this-poo")
        try tap(phone, "Delete poo")
        XCTAssertTrue(fire.waitForNonExistence(timeout: patience), "it's still in Riley's feed")
        phone.shot("deleted")
        try phone.post("deleted")
        try phone.wait(for: "saw-it-go", timeout: turn)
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
        try leaveFirstRun(phone)
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        phone.goHome()
        try phone.post("away")

        try phone.wait(for: "dropped", timeout: turn)
        try hear(phone, "Riley")
        try await visit(phone)
        await record(phone, "stop")
        // Jordan's own is on top now, and only Riley's under it can be reacted to.
        try phone.tap(app.buttons["feed.react"].firstMatch, "Riley's drop", timeout: patience)
        try tap(phone, "react.Fire")
        XCTAssertTrue(app.buttons["react.Fire"].waitForNonExistence(timeout: patience))
        phone.shot("reacted")
        phone.goHome()
        try phone.post("reacted")

        let picked = try phone.wait(for: "sent-again", timeout: turn)
        // Riley has flushed again, so this is the loo of somebody who has gone.
        try hear(phone, picked)
        try isTooLate(phone, "riley-has-flushed")
        try tap(phone, "visit.done")
        XCTAssertTrue(app.buttons["play.area"].waitForNonExistence(timeout: patience))
        try openTab(phone, "Feed")
        try saysTwice(picked)
        phone.shot("both-say-it")
        let mine = app.descendants(matching: .any).matching(NSPredicate(format: "label == '🔥 from You'")).firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: patience))
        phone.goHome()
        try phone.post("read-both")
        try phone.wait(for: "deleted", timeout: turn)
        app.activate()
        try openTab(phone, "Feed")
        XCTAssertTrue(mine.waitForNonExistence(timeout: patience), "Riley's deleted poo is still in Jordan's feed, with its reaction")
        phone.shot("rileys-is-gone")
        try phone.post("saw-it-go")
        // Riley's test still needs this one: when either ends, the other stops waiting.
        try phone.wait(for: "done", timeout: turn)
    }

    /// Somebody who joined with only a phone number, and never touched the switch, is found by picking them from contacts.
    /// Jordan's number is one the simulator's own Kate Bell has.
    @MainActor func testFinder() async throws {
        let phone = try OuroPhone(self)
        try launch(phone)
        try await signUp(phone, as: "Riley")
        try phone.wait(for: "joined", timeout: turn)
        try tap(phone, "invite.text")
        let kate = app.staticTexts.matching(NSPredicate(format: "label == 'Kate Bell'"))
        try phone.tap(kate.firstMatch, "Kate Bell", timeout: patience)
        try tap(phone, "Done")
        XCTAssertTrue(app.buttons["Add Kate"].firstMatch.waitForExistence(timeout: patience), "Jordan wasn't found by number")
        XCTAssertTrue(app.staticTexts["Already here as @jordan"].firstMatch.exists)
        phone.shot("found-by-number")
        try tap(phone, "Add Kate")
        XCTAssertTrue(app.buttons["Asked Kate"].firstMatch.waitForExistence(timeout: patience))
        try phone.post("asked")
        try phone.wait(for: "done", timeout: turn)
    }

    @MainActor func testFound() async throws {
        let phone = try OuroPhone(self)
        try launch(phone)
        try await signUp(phone, as: "Jordan", with: "+15555648583")
        XCTAssertTrue(app.buttons["duo.solo"].waitForExistence(timeout: patience))
        try phone.post("joined")
        try phone.wait(for: "asked", timeout: turn)
        try goSolo(phone)
        let notNow = app.buttons["onboarding.skipNotify"]
        if notNow.waitForExistence(timeout: 20) { try tap(phone, "onboarding.skipNotify") }
        try openTab(phone, "Pals")
        XCTAssertTrue(app.buttons["pals.accept"].firstMatch.waitForExistence(timeout: patience), "Riley's request isn't there")
        phone.shot("asked-by-riley")
        try phone.post("done")
    }

    /// Felix says "Not now" both times, and Nora sends one. Nora reads that it was sent, which is true, and Felix can see
    /// that pings are off and turn them on.
    @MainActor func testSender() async throws {
        let phone = try OuroPhone(self)
        try launch(phone, tapsNewest: false)
        try await signUp(phone, as: "Nora")
        try tap(phone, "duo.another")
        try tap(phone, "invite.share")
        copyFromTheShareSheet(app, patience: patience)
        try tap(phone, "onboarding.skipNotify")
        try goSolo(phone)
        try openTab(phone, "Pals")
        let mine = app.buttons["pals.myCode"]
        XCTAssertTrue(mine.waitForExistence(timeout: patience))
        try phone.post("invite", XCTUnwrap(mine.label.split(separator: " ").last.map(String.init)))

        try phone.wait(for: "said-no-twice", timeout: turn)
        phone.goHome()
        app.activate()
        try openTab(phone, "Drop")
        try tap(phone, "wheel.drop")
        let words = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Sent to 1 pal.'")).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: patience), "Nora should read that it was sent")
        phone.shot("sent")
        try phone.post("dropped")
        try phone.wait(for: "done", timeout: turn)
    }

    @MainActor func testPingsOff() async throws {
        let phone = try OuroPhone(self)
        let code = try phone.wait(for: "invite", timeout: turn)
        try launch(phone, tapsNewest: false)
        app.open(try XCTUnwrap(URL(string: "poopalz://p/\(code)")))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Nora (@'")).firstMatch.waitForExistence(timeout: patience))
        try await signUp(phone, as: "Felix")
        try tap(phone, "onboarding.skipNotify")
        try leaveFirstRun(phone)
        try tap(phone, "wheel.drop")
        try tap(phone, "celebration.done")
        try tap(phone, "onboarding.skipNotify")
        try phone.post("said-no-twice")

        try phone.wait(for: "dropped", timeout: turn)
        try openTab(phone, "Me")
        let off = app.buttons.matching(NSPredicate(format: "identifier == 'me.pings' AND label BEGINSWITH 'Pings are off'")).firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: patience), "nothing tells Felix that pings are off")
        phone.shot("pings-are-off")
        off.tap()
        try phone.allowNotifications(timeout: patience)
        // GitHub's simulators can't register, so there it may say that instead.
        XCTAssertTrue(off.waitForNonExistence(timeout: patience), "it still says they're off")
        XCTAssertTrue(app.buttons["me.settings"].exists, "Felix isn't on Me any more")
        phone.shot("pings-are-on")
        try phone.post("done")
    }

    /// Nora and Felix have a streak. Over a week later Nora adds two they'd forgotten, on dates in a row, and moves an old one.
    /// Felix sees them where they belong, hears nothing, and the streak is still there on both phones.
    @MainActor func testForgetful() async throws {
        let phone = try OuroPhone(self)
        let port = try XCTUnwrap(phone.backendPort)
        try launch(phone, tapsNewest: false)
        try await signUp(phone, as: "Nora")
        try tap(phone, "duo.another")
        try tap(phone, "invite.share")
        copyFromTheShareSheet(app, patience: patience)
        try tap(phone, "onboarding.skipNotify")
        try goSolo(phone)
        try openTab(phone, "Pals")
        let mine = app.buttons["pals.myCode"]
        XCTAssertTrue(mine.waitForExistence(timeout: patience))
        try phone.post("invite", XCTUnwrap(mine.label.split(separator: " ").last.map(String.init)))
        try phone.wait(for: "joined", timeout: turn)
        // GitHub's Macs can't get a push, so the helper gives Felix a phone and counts its pushes.
        _ = try await Self.ask("phone/Felix", port: port, or: "Felix got no phone")
        try openTab(phone, "Drop")
        try tap(phone, "wheel.drop")
        try tap(phone, "celebration.done")
        XCTAssertTrue(app.buttons["play.area"].waitForNonExistence(timeout: patience))
        let one = try await Self.ask("pings", port: port, or: "Felix was never pinged about the first")
        XCTAssertEqual(one, "1")
        try phone.post("dropped")
        try phone.wait(for: "reacted", timeout: turn)

        // Now it's eight days later: long enough that two dates nobody answered would have ended the streak.
        let older = try await Self.ask("days-pass/8", port: port, or: "the days wouldn't pass")
        XCTAssertEqual(older, "1")
        try streakIsAlive(phone, with: "Felix", "streak-before")
        try openTab(phone, "Me")
        try tap(phone, "me.log")
        for day in [6, 5] {
            try tap(phone, "log.addEarlier")
            let middle = app.buttons["earlier.drop"].firstMatch
            XCTAssertTrue(middle.waitForExistence(timeout: patience))
            pick(daysAgo: day, in: app.datePickers["earlier.when"].firstMatch, of: app, patience: patience)
            app.descendants(matching: .any)["earlier"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.41, dy: 0.88)).tap()
            let turned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Add it, with #beer'"), object: middle)
            XCTAssertEqual(XCTWaiter().wait(for: [turned], timeout: patience), .completed, "the wheel didn't turn to #beer")
            phone.shot("adding-\(day)-days-ago")
            try tap(phone, "earlier.drop")
            XCTAssertTrue(middle.waitForNonExistence(timeout: patience))
        }
        let sent = app.buttons.matching(NSPredicate(format: "identifier == 'log.row' AND label CONTAINS[c] 'beer' AND label CONTAINS 'Sent to pals'"))
        XCTAssertTrue(sent.element(boundBy: 1).waitForExistence(timeout: patience), "both should be in Nora's log, and sent")
        phone.shot("both-in-the-log")
        // The first one of all is on top in the log. It was really three days ago.
        try tap(phone, "log.row")
        pick(daysAgo: 3, in: app.datePickers["details.when"].firstMatch, of: app, patience: patience)
        try tap(phone, "details.done")
        XCTAssertTrue(app.buttons["details.done"].waitForNonExistence(timeout: patience))
        phone.shot("moved-in-the-log")
        try streakIsAlive(phone, with: "Felix", "streak-after")
        let after = try await Self.ask("pings", port: port, or: "Felix was never pinged")
        XCTAssertEqual(after, "1", "Felix was pinged about one from earlier, or a changed time")
        try phone.post("added")
        try phone.wait(for: "seen", timeout: turn)
        let end = try await Self.ask("pings", port: port, or: "Felix was never pinged")
        XCTAssertEqual(end, "1", "Felix was pinged later on")
        try phone.post("done")
    }

    @MainActor func testPalOfForgetful() async throws {
        let phone = try OuroPhone(self)
        let code = try phone.wait(for: "invite", timeout: turn)
        try launch(phone, tapsNewest: false)
        app.open(try XCTUnwrap(URL(string: "poopalz://p/\(code)")))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Nora (@'")).firstMatch.waitForExistence(timeout: patience))
        try await signUp(phone, as: "Felix")
        try tap(phone, "onboarding.skipNotify")
        try leaveFirstRun(phone)
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        phone.goHome()
        try phone.post("joined")
        try phone.wait(for: "dropped", timeout: turn)
        app.activate()
        try openTab(phone, "Feed")
        try phone.tap(app.buttons["feed.react"].firstMatch, "Nora's drop", timeout: patience)
        try tap(phone, "react.Fire")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == '🔥 from You'")).firstMatch.waitForExistence(timeout: patience))
        phone.shot("reacted")
        phone.goHome()
        try phone.post("reacted")

        try phone.wait(for: "added", timeout: turn * 2)
        app.activate()
        try openTab(phone, "Feed")
        // Newest first: the one Nora moved, then the two from earlier.
        for (index, days) in [3, 5, 6].enumerated() {
            let line = app.staticTexts.matching(NSPredicate(format: "identifier == 'feed.subline' AND label CONTAINS '\(days) days ago'")).firstMatch
            XCTAssertTrue(line.waitForExistence(timeout: patience), "nothing of Nora's from \(days) days ago is in Felix's feed")
            XCTAssertEqual(app.staticTexts.matching(identifier: "feed.subline").element(boundBy: index).label, line.label, "it's in the wrong place")
        }
        phone.shot("three-of-noras")
        try streakIsAlive(phone, with: "Nora", "streak-on-felixs")
        try phone.post("seen")
        try phone.wait(for: "done", timeout: turn)
    }

    /// Pals is where it says so. The number is one: a date one of them went and the other answered.
    @MainActor private func streakIsAlive(_ phone: OuroPhone, with pal: String, _ shot: String) throws {
        phone.goHome()
        app.activate()
        try openTab(phone, "Pals")
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "\(pal) 🔥 1")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: patience), "the streak with \(pal) is gone")
        // Long enough for a newer answer to take its place.
        XCTAssertFalse(row.waitForNonExistence(timeout: 10), "the streak with \(pal) went")
        phone.shot(shot)
    }

    /// Nora sends one with no signal and puts the phone away. The signal comes back, nobody touches the phone, and Felix
    /// gets it.
    @MainActor func testNoSignal() async throws {
        let phone = try OuroPhone(self)
        let port = try XCTUnwrap(phone.backendPort)
        try launch(phone, tapsNewest: false)
        try await signUp(phone, as: "Nora")
        try tap(phone, "duo.another")
        try tap(phone, "invite.share")
        copyFromTheShareSheet(app, patience: patience)
        try tap(phone, "onboarding.skipNotify")
        try goSolo(phone)
        try openTab(phone, "Pals")
        let mine = app.buttons["pals.myCode"]
        XCTAssertTrue(mine.waitForExistence(timeout: patience))
        try phone.post("invite", XCTUnwrap(mine.label.split(separator: " ").last.map(String.init)))
        try phone.wait(for: "joined", timeout: turn)
        try openTab(phone, "Drop")
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))

        // GitHub's Macs can't get a push, so the helper gives Felix a phone and takes its pushes itself.
        _ = try await Self.ask("phone/Felix", port: port, or: "Felix got no phone")
        _ = try await Self.ask("signal/off", port: port, or: "the signal wouldn't go")
        try tap(phone, "wheel.drop")
        let words = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Will tell your pals when'")).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: patience), "Nora should read that it's waiting")
        phone.shot("waiting")
        phone.goHome()
        // Past the half a minute an app gets to finish up. A test keeps the app awake after that, so the Mac stops it, and
        // only iOS can send it.
        try await Task.sleep(for: .seconds(40))
        let simulator = try XCTUnwrap(ProcessInfo.processInfo.environment["SIMULATOR_UDID"])
        let asleep = try await Self.ask("sleep/\(simulator)", port: port, for: 20, or: "Poopalz wasn't running to be put to sleep")
        XCTAssertTrue(asleep.hasPrefix("T"), "Poopalz is still awake: \(asleep)")
        _ = try await Self.ask("signal/on", port: port, or: "the signal wouldn't come back")
        let took = try await Self.ask("dropped", port: port, for: turn, or: "the poo never went by itself")
        print("walk: it went \(took) s after the signal")
        let pinged = try await Self.ask("pings", port: port, for: 30, or: "Felix was never pinged")
        XCTAssertEqual(pinged, "1", "before anybody opened anything")
        _ = try await Self.ask("wake/\(simulator)", port: port, for: 20, or: "Poopalz wouldn't wake")
        XCTAssertNotEqual(app.state, .runningForeground)
        try phone.post("sent")
        try phone.wait(for: "seen", timeout: turn)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: patience))
        // Still in the loo she left, then the wheel under it.
        let sent = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Sent to 1 pal.'")).firstMatch
        XCTAssertTrue(sent.waitForExistence(timeout: patience), "Nora's loo should say it was sent")
        XCTAssertFalse(words.exists, "Nora's loo still says it's waiting")
        phone.shot("sent-by-itself")
        try tap(phone, "celebration.done")
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'waiting to tell your pals'")).firstMatch.exists, "The wheel still says one is waiting")
        // Long enough for a second one to turn up.
        try await Task.sleep(for: .seconds(10))
        let after = try await Self.ask("pings", port: port, or: "Felix was never pinged")
        XCTAssertEqual(after, "1", "with Nora's app awake and open again")
        try phone.post("done")
    }

    @MainActor func testGetsItAnyway() async throws {
        let phone = try OuroPhone(self)
        let code = try phone.wait(for: "invite", timeout: turn)
        try launch(phone, tapsNewest: false)
        app.open(try XCTUnwrap(URL(string: "poopalz://p/\(code)")))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Nora (@'")).firstMatch.waitForExistence(timeout: patience))
        try await signUp(phone, as: "Felix")
        try tap(phone, "onboarding.skipNotify")
        try leaveFirstRun(phone)
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        phone.goHome()
        try phone.post("joined")
        try phone.wait(for: "sent", timeout: turn * 2)
        app.activate()
        try openTab(phone, "Feed")
        XCTAssertTrue(app.buttons["feed.react"].firstMatch.waitForExistence(timeout: patience), "Nora's isn't in Felix's feed")
        XCTAssertEqual(app.buttons.matching(identifier: "feed.react").count, 1)
        phone.shot("noras-came")
        try phone.post("seen")
        try phone.wait(for: "done", timeout: turn)
    }

    /// A pal comes in from the push itself, on a Mac that gets real ones. scripts/walk-sender.mjs plays Riley, the sender:
    /// first while Riley is still there, then the same with the app closed for good, then after Riley has left.
    @MainActor func testPalComesInByPush() async throws {
        let phone = try OuroPhone(self)
        try XCTSkipUnless(phone.getsPushes, "Only a real push shows this.")
        let code = try phone.wait(for: "invite", timeout: turn)
        try launch(phone)
        app.open(try XCTUnwrap(URL(string: "poopalz://p/\(code)")))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Riley (@'")).firstMatch.waitForExistence(timeout: patience))
        try await signUp(phone, as: "Jordan")
        XCTAssertTrue(app.staticTexts["You and Riley are a duo!"].waitForExistence(timeout: patience))
        try sayYesToPushes(phone, asked: "Want to know when Riley drops one?")
        try leaveFirstRun(phone)
        _ = try await Self.ask("device", port: XCTUnwrap(phone.backendPort), or: "this phone never registered for pushes")
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))

        // Riley is there: the push opens Riley's screen, and "Me too!" lands on it.
        phone.goHome()
        try phone.post("away")
        try hear(phone, "Riley dropped a good ol' poo")
        try isOnRileysScreen(phone, "in-by-push")
        try chuck(at: 0.4, 0.3)
        try phone.post("chucked")
        try tap(phone, "visit.meToo")
        try meToo(phone, "#beer", at: 0.41, 0.88)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Poop synced!'")).firstMatch.waitForExistence(timeout: patience))
        phone.shot("poop-synced")
        try phone.post("me-too")
        try phone.wait(for: "left", timeout: turn)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'play.here' AND label == 'Here: you'")).firstMatch.waitForExistence(timeout: patience), "Riley is still in the row")
        try tap(phone, "visit.done")
        XCTAssertTrue(app.buttons["play.area"].waitForNonExistence(timeout: patience))
        try expectLog(phone, "See your 1 drop", "logged-from-the-screen")

        // The app isn't running at all: the push starts it, straight onto Riley's screen.
        app.terminate()
        try phone.post("closed")
        try hear(phone, "The coffee kicked in. Riley")
        try isOnRileysScreen(phone, "in-by-push-from-closed")
        try tap(phone, "visit.done")
        phone.goHome()
        try phone.post("away-again")

        // Riley has gone: the push still opens Riley's loo, which says so, with "I'm pooing now!" on it.
        try phone.wait(for: "gone", timeout: turn)
        try hear(phone, "Ring of fire! Riley")
        try isTooLate(phone, "after-riley-left")
        try tap(phone, "visit.meToo")
        try meToo(phone, "#gassy", at: 0.695, 0.162)
        XCTAssertTrue(app.buttons["visit.meToo"].waitForNonExistence(timeout: patience))
        phone.shot("me-too-after-riley-left")
        try tap(phone, "visit.done")
        XCTAssertTrue(app.buttons["play.area"].waitForNonExistence(timeout: patience))
        try expectLog(phone, "See all 2 drops", "logged-from-the-late-loo")
        try phone.post("done")
    }

    /// Riley flushes before Jordan comes. The first time Jordan is still there when Riley taps the ping, the second time
    /// Jordan has left and Riley's app is closed, and the third time Riley never taps it and hears about Jordan in the next loo.
    @MainActor func testComesBack() async throws {
        let phone = try OuroPhone(self)
        let port = try XCTUnwrap(phone.backendPort)
        try launch(phone, tapsNewest: false)
        try await signUp(phone, as: "Riley")
        try tap(phone, "duo.another")
        try tap(phone, "invite.share")
        copyFromTheShareSheet(app, patience: patience)
        try sayYesToPushes(phone, asked: "Want to know when your pal joins?")
        try goSolo(phone)
        try openTab(phone, "Pals")
        let mine = app.buttons["pals.myCode"]
        XCTAssertTrue(mine.waitForExistence(timeout: patience))
        try phone.post("invite", XCTUnwrap(mine.label.split(separator: " ").last.map(String.init)))
        try phone.wait(for: "joined", timeout: turn)
        // The helper takes Riley's pushes for Apple, and shows each on this simulator as it was sent.
        _ = try await Self.ask("phone/Riley", port: port, or: "Riley got no phone")

        try dropAndFlush(phone)
        try phone.post("flushed")
        try phone.wait(for: "chucked", timeout: turn)
        try await tapTheLatePing(phone, "ping")
        try seeInTheRow("Jordan")
        // Five flew up by themselves, and Jordan chucked three more.
        try see("what Jordan chucked isn't there") { $0.things.count >= 8 }
        try isBackInOwnLoo()
        phone.shot("back-in-with-jordan")
        try phone.post("back")
        try phone.wait(for: "saw-riley", timeout: turn)
        try tap(phone, "visit.done")
        XCTAssertTrue(app.buttons["play.area"].waitForNonExistence(timeout: patience))
        try expectLog(phone, "See your 1 drop", "coming-back-is-no-poo")

        try dropAndFlush(phone)
        try phone.post("flushed-again")
        try phone.wait(for: "left", timeout: turn)
        try await tapTheLatePing(phone, "ping-after-jordan-left", closed: true)
        XCTAssertTrue(jordanCameBy.waitForExistence(timeout: patience), "Riley's loo doesn't say Jordan came")
        try isBackInOwnLoo()
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'play.here' AND label CONTAINS 'Jordan'")).firstMatch.exists, "Jordan has left, and looks as if they're there")
        phone.shot("back-in-after-jordan-left")
        // Once it has been up long enough to read, it isn't said again next time. If the first visit were told again too,
        // this would say something else by now.
        try await Task.sleep(for: .seconds(14))
        XCTAssertTrue(jordanCameBy.exists, "the visit you were both there for was told again")
        try tap(phone, "visit.done")
        XCTAssertTrue(app.buttons["play.area"].waitForNonExistence(timeout: patience))

        try dropAndFlush(phone)
        try phone.post("flushed-for-good")
        try phone.wait(for: "left-again", timeout: turn)
        app.activate()
        try openTab(phone, "Drop")
        try tap(phone, "wheel.drop")
        XCTAssertTrue(jordanCameBy.waitForExistence(timeout: patience), "the next loo doesn't say Jordan came")
        XCTAssertTrue(app.buttons["celebration.done"].exists, "this one is a poo, with a flush")
        phone.shot("the-next-visit")
        // With two visits to tell about it would soon say something else.
        try await Task.sleep(for: .seconds(20))
        XCTAssertTrue(jordanCameBy.exists, "the visit from before was told again")
        try tap(phone, "celebration.done")
        XCTAssertTrue(app.buttons["play.area"].waitForNonExistence(timeout: patience))
        try expectLog(phone, "See all 4 drops", "four-poos")
        try phone.post("done")
    }

    @MainActor func testLatePal() async throws {
        let phone = try OuroPhone(self)
        let code = try phone.wait(for: "invite", timeout: turn)
        try launch(phone)
        app.open(try XCTUnwrap(URL(string: "poopalz://p/\(code)")))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Riley (@'")).firstMatch.waitForExistence(timeout: patience))
        try await signUp(phone, as: "Jordan")
        try tap(phone, "onboarding.skipNotify")
        try leaveFirstRun(phone)
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: patience))
        phone.goHome()
        try phone.post("joined")

        try phone.wait(for: "flushed", timeout: turn)
        try comeLate(phone, "late-and-inside")
        try phone.post("chucked")
        try phone.wait(for: "back", timeout: turn)
        try seeInTheRow("Riley")
        phone.shot("riley-is-back")
        try phone.post("saw-riley")
        try leave(phone, home: false)
        // Riley coming back told nobody anything new.
        try openTab(phone, "Feed")
        let pals = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'feed.name' AND label BEGINSWITH[c] 'Riley'"))
        XCTAssertTrue(pals.firstMatch.waitForExistence(timeout: patience))
        // It opens with the feed it had, so the new one gets time to come.
        try await Task.sleep(for: .seconds(15))
        XCTAssertEqual(pals.count, 1, "coming back looks like another poo in Jordan's feed")
        phone.shot("one-poo-in-jordans-feed")
        phone.goHome()

        try phone.wait(for: "flushed-again", timeout: turn)
        try comeLate(phone, "late-again")
        try leave(phone)
        try phone.post("left")

        try phone.wait(for: "flushed-for-good", timeout: turn)
        try comeLate(phone, "late-a-third-time")
        try leave(phone)
        try phone.post("left-again")
        try phone.wait(for: "done", timeout: turn)
    }

    @MainActor private var jordanCameBy: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Jordan came by at' AND label ENDSWITH 'chucked these in.'")).firstMatch
    }

    @MainActor private func dropAndFlush(_ phone: OuroPhone) throws {
        try openTab(phone, "Drop")
        try tap(phone, "wheel.drop")
        try tap(phone, "celebration.done")
        XCTAssertTrue(app.buttons["play.area"].waitForNonExistence(timeout: patience))
        phone.goHome()
    }

    /// Taps the ping about a pal who came too late, as the server worded it. `closed`: the app isn't running, so the tap starts it.
    @MainActor private func tapTheLatePing(_ phone: OuroPhone, _ shot: String, closed: Bool = false) async throws {
        if closed { app.terminate() }
        let simulator = try XCTUnwrap(ProcessInfo.processInfo.environment["SIMULATOR_UDID"])
        let words = try await Self.ask("banner/\(simulator)", port: XCTUnwrap(phone.backendPort), or: "Riley was never pinged")
        XCTAssertTrue(words.contains("Jordan") && words.contains("your loo"), "Riley was told: \(words)")
        let ping = XCUIApplication(bundleIdentifier: "com.apple.springboard").descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'your loo'")).firstMatch
        XCTAssertTrue(ping.waitForExistence(timeout: 60), "the ping never showed: \(words)")
        phone.shot(shot)
        if closed { XCTAssertEqual(app.state, .notRunning, "the app was already running") }
        ping.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: patience), "the app didn't open")
    }

    @MainActor private func isBackInOwnLoo() throws {
        let out = app.buttons["visit.done"]
        XCTAssertTrue(out.waitForExistence(timeout: patience), "the ping didn't open Riley's loo")
        XCTAssertEqual(out.label, "Bye!", "coming back isn't a poo, so there's nothing to flush")
        XCTAssertFalse(app.buttons["visit.meToo"].exists)
    }

    @MainActor private func comeLate(_ phone: OuroPhone, _ shot: String) throws {
        app.activate()
        try isTooLate(phone, shot)
        for place in [(0.3, 0.25), (0.7, 0.2), (0.5, 0.4)] { try chuck(at: place.0, place.1) }
        phone.shot("\(shot)-chucked")
    }

    @MainActor private func leave(_ phone: OuroPhone, home: Bool = true) throws {
        try tap(phone, "visit.done")
        XCTAssertTrue(app.buttons["play.area"].waitForNonExistence(timeout: patience))
        if home { phone.goHome() }
    }

    /// In Riley's loo, which says Riley has gone.
    @MainActor private func isTooLate(_ phone: OuroPhone, _ shot: String) throws {
        let title = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Riley has flushed! 🚽'")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: patience), "Jordan isn't in the loo Riley left")
        XCTAssertTrue(app.buttons["visit.meToo"].exists)
        phone.shot(shot)
    }

    @MainActor private func isOnRileysScreen(_ phone: OuroPhone, _ shot: String) throws {
        XCTAssertTrue(app.buttons["visit.meToo"].waitForExistence(timeout: patience), "the push didn't open Riley's screen")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Riley is in here with you'")).firstMatch.waitForExistence(timeout: patience))
        XCTAssertFalse(app.buttons["visit.meToo"].waitForNonExistence(timeout: 30), "Riley's screen closed by itself")
        phone.shot(shot)
    }

    /// What your own log holds, on this phone.
    @MainActor private func expectLog(_ phone: OuroPhone, _ words: String, _ shot: String) throws {
        try openTab(phone, "Me")
        let log = app.buttons.matching(NSPredicate(format: "identifier == 'me.log' AND label == %@", words)).firstMatch
        XCTAssertTrue(log.waitForExistence(timeout: patience), "the log doesn't say \(words)")
        phone.shot(shot)
    }

    // MARK: Riley's loo

    /// Riley's side: one comes from Jordan, Riley flings it, Jordan drops one too, and Riley leaves.
    @MainActor private func messAbout(_ phone: OuroPhone) async throws {
        try phone.wait(for: "chucked", timeout: turn)
        try see("Jordan's isn't on Riley's screen") { $0.things.contains { $0.by == 1 } }
        try seeInTheRow("Jordan")
        phone.shot("jordan-chucked")

        // Riley flings one of Jordan's, and it goes the same way on both phones. Straight up and well to one side, as one
        // that comes down in the 🚽 is gone.
        let theirs = try XCTUnwrap(try see("nothing came to rest") { $0.resting }.things.last { $0.by == 1 && abs($0.x - 0.5) > 0.25 })
        let area = app.buttons["play.area"]
        area.coordinate(withNormalizedOffset: CGVector(dx: theirs.x, dy: theirs.y))
            .press(forDuration: 0.1, thenDragTo: area.coordinate(withNormalizedOffset: CGVector(dx: theirs.x, dy: 0.1)), withVelocity: .fast, thenHoldForDuration: 0)
        phone.shot("riley-flings")
        let flung = try XCTUnwrap(try see("Riley's fling did nothing") { $0.resting && $0.things.last?.by == 0 && ($0.things.last?.n ?? 0) > 1 }.things.last)
        try phone.post("flung", flung.words)
        try phone.wait(for: "saw-it", timeout: turn)

        // Jordan's connection dropped and came back: what Riley does next still gets there.
        try phone.wait(for: "back", timeout: turn)
        try chuck(at: 0.7, 0.35)
        let next = try XCTUnwrap(try see("Riley's own didn't land") { $0.resting && $0.things.last?.by == 0 && $0.things.last?.id != flung.id }.things.last)
        try phone.post("chucked-again", next.words)

        try phone.wait(for: "me-too", timeout: turn)
        let synced = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Poop synced!'")).firstMatch
        XCTAssertTrue(synced.waitForExistence(timeout: patience), "Riley never saw Jordan's land")
        try seeInTheRow("Jordan, having a beer one")
        phone.shot("poop-synced")

        // Riley lets one go over the 🚽, and both phones show the same score.
        let one = try XCTUnwrap(try see("nothing to throw") { $0.resting && !$0.things.isEmpty }.things.last)
        area.coordinate(withNormalizedOffset: CGVector(dx: one.x, dy: one.y))
            .press(forDuration: 0.1, thenDragTo: area.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)), withVelocity: .slow, thenHoldForDuration: 0.5)
        let score = try see("Riley's didn't go in") { $0.score > 0 }.score
        phone.shot("riley-scored")
        try phone.post("scored", String(score))
        try phone.wait(for: "saw-the-score", timeout: turn)
        try tap(phone, "celebration.done")
        XCTAssertTrue(app.buttons["play.area"].waitForNonExistence(timeout: patience))
    }

    /// Jordan's side, from the push to Riley leaving.
    @MainActor private func visit(_ phone: OuroPhone) async throws {
        XCTAssertTrue(app.buttons["visit.meToo"].waitForExistence(timeout: patience), "Jordan never got to Riley's screen")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Riley is in here with you'")).firstMatch.exists)
        // What was there already is there for Jordan too.
        try see("Riley's things aren't there") { !$0.things.isEmpty }
        phone.shot("riley-is-in-there")
        for place in [(0.3, 0.25), (0.7, 0.2), (0.5, 0.4)] { try chuck(at: place.0, place.1) }
        app.buttons["play.area"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(forDuration: 1.5)
        phone.shot("jordan-pours")
        try phone.post("chucked")

        let flung = try phone.wait(for: "flung", timeout: turn)
        try see("Riley's fling isn't the same on Jordan's phone") { state in state.things.contains { $0.isWhere(flung) } }
        phone.shot("saw-the-fling")
        try phone.post("saw-it")

        // Off to another app: the line closes. Coming back opens it again, with everything where it was.
        phone.goHome()
        // Opened before iOS has put it away, it goes away after all, and stays there.
        let end = Date.now.addingTimeInterval(patience)
        while !app.wait(for: .runningBackground, timeout: 1), app.state == .runningForeground, Date.now < end {}
        XCTAssertNotEqual(app.state, .runningForeground, "iOS never put Poopalz away")
        app.activate()
        try see("Jordan came back to an empty screen") { state in state.things.contains { $0.isWhere(flung) } }
        try phone.post("back")
        let next = try phone.wait(for: "chucked-again", timeout: turn)
        try see("Jordan's phone never reconnected") { state in state.things.contains { $0.isWhere(next) } }

        // Off, and back in from the feed, because Riley is still there.
        try tap(phone, "visit.done")
        XCTAssertTrue(app.buttons["feed.bargeIn"].firstMatch.waitForExistence(timeout: patience), "the feed has no way in")
        phone.shot("barge-in")
        try tap(phone, "feed.bargeIn")
        try see("Jordan barged in to an empty screen") { state in state.things.contains { $0.isWhere(next) } }

        try tap(phone, "visit.meToo")
        XCTAssertTrue(app.buttons["meToo.drop"].waitForExistence(timeout: patience))
        phone.shot("me-too")
        try meToo(phone, "#beer", at: 0.41, 0.88)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Poop synced!'")).firstMatch.waitForExistence(timeout: patience))
        phone.shot("poop-synced")
        try phone.post("me-too")

        let score = try phone.wait(for: "scored", timeout: turn)
        try see("Jordan's phone has another score than \(score)") { String($0.score) == score }
        phone.shot("same-score")
        try phone.post("saw-the-score")

        try phone.wait(for: "left", timeout: turn)
        // Riley's flush takes everything down the pan on Jordan's phone too, but Jordan isn't done.
        try see("Riley flushed and nothing went") { $0.things.isEmpty }
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'play.here' AND label == 'Here: you'")).firstMatch.waitForExistence(timeout: patience), "Riley is still in the row")
        phone.shot("riley-flushed")
        try chuck(at: 0.4, 0.3)
        try see("Jordan can't go on alone") { !$0.things.isEmpty }
        try tap(phone, "visit.done")
        // Jordan went too, so it's back to the wheel, which asks how that was.
        XCTAssertTrue(app.buttons["play.area"].waitForNonExistence(timeout: patience))
        phone.shot("how-was-it")
        try tap(phone, "wheel.howWasIt")
        phone.shot("how-did-it-go")
        try tap(phone, "details.done")
        try openTab(phone, "Feed")
        XCTAssertTrue(app.buttons["feed.react"].firstMatch.waitForExistence(timeout: patience))
    }

    /// Riley sent this line twice, and The Toilet shows it on both.
    @MainActor private func saysTwice(_ line: String) throws {
        let both = app.staticTexts.matching(NSPredicate(format: "identifier == 'feed.line' AND label == %@", line)).element(boundBy: 1)
        XCTAssertTrue(both.waitForExistence(timeout: patience), "The Toilet doesn't show \"\(line)\" on both of Riley's")
    }

    /// The row of faces reads as one line.
    @MainActor private func seeInTheRow(_ words: String) throws {
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'play.here' AND label CONTAINS %@", words)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: patience), "\(words) isn't in the row")
    }

    /// What's on the screen, as `PlayRoom.state` tells it.
    private struct Screen {
        struct Thing {
            var id: String, by: Int, n: Int, x: Double, y: Double
            var words: String { "\(id) \(by) \(n) \(Int(x * 1000)),\(Int(y * 1000))" }

            init?(_ words: Substring) {
                let parts = words.split(whereSeparator: { " ,".contains($0) })
                guard parts.count == 5, let by = Int(parts[1]), let n = Int(parts[2]), let x = Double(parts[3]), let y = Double(parts[4]) else { return nil }
                (id, self.by, self.n, self.x, self.y) = (String(parts[0]), by, n, x / 1000, y / 1000)
            }

            /// The same thing after the same touch, in the same place give or take 1% of the screen.
            func isWhere(_ words: String) -> Bool {
                guard let other = Thing(words[...]) else { return false }
                return id == other.id && by == other.by && n == other.n && abs(x - other.x) < 0.01 && abs(y - other.y) < 0.01
            }
        }

        var resting: Bool
        var score: Int
        var things: [Thing]

        init(_ value: String) {
            resting = value.hasPrefix("resting")
            score = value.split(separator: "|").first?.split(separator: " ").last.flatMap { Int($0) } ?? 0
            things = value.split(separator: "|").dropFirst().compactMap(Thing.init)
        }
    }

    /// Waits until the screen shows something, and gives what it showed.
    @MainActor @discardableResult private func see(_ problem: String, _ ready: (Screen) -> Bool) throws -> Screen {
        let area = app.buttons["play.area"]
        XCTAssertTrue(area.waitForExistence(timeout: patience), "there's no loo")
        var last = ""
        let end = Date.now.addingTimeInterval(patience)
        while Date.now < end {
            last = area.value as? String ?? ""
            let screen = Screen(last)
            if ready(screen) { return screen }
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTFail("\(problem). It showed: \(last)")
        throw XCTestError(.timeoutWhileWaiting)
    }

    @MainActor private func chuck(at x: Double, _ y: Double) throws {
        let area = app.buttons["play.area"]
        XCTAssertTrue(area.waitForExistence(timeout: patience), "there's no loo")
        area.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
    }

    /// Films both phones where scripts/walk-api.mjs is told to. A walk is no worse without a film.
    @MainActor private func record(_ phone: OuroPhone, _ what: String) async {
        guard let port = phone.backendPort, let address = URL(string: "http://127.0.0.1:\(port)/film/\(what)") else { return }
        _ = try? await URLSession.shared.data(from: address)
    }

    // MARK: Steps both take

    @MainActor private func launch(_ phone: OuroPhone, tapsNewest: Bool = true) throws {
        let api = try XCTUnwrap(phone.backendPort2)
        app.launchArguments = ["-PoopalzAPIBase", "http://127.0.0.1:\(api)", "-PoopalzReset", "YES", "-PoopalzPlayState", "YES"]
        // With no push to tap, coming back to the app does what tapping it does.
        if tapsNewest, !phone.getsPushes { app.launchArguments += ["-PoopalzTapNewest", "YES"] }
        app.launch()
    }

    /// Hello, a code by email or text, then a name.
    @MainActor private func signUp(_ phone: OuroPhone, as name: String, with number: String? = nil) async throws {
        let contact = number ?? "\(name.lowercased())@example.com"
        try tap(phone, "onboarding.start")
        try phone.type(contact, into: app.textFields["signin.contact"].firstMatch, "signin.contact", timeout: patience)
        try tap(phone, "signin.send")
        let code = app.textFields["signin.code"].firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: patience))
        let digits = try await Self.ask("code?to=\(contact.replacingOccurrences(of: "+", with: "%2B"))", port: XCTUnwrap(phone.backendPort), or: "no code went to \(contact)")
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

    @MainActor private func tap(_ phone: OuroPhone, _ id: String) throws {
        let button = app.buttons[id].firstMatch
        // OuroPhone asks whether it can be tapped, which fails the test if it's still arriving and has no place yet. Ouro UI's
        // main waits for that itself, so this can go with the release after 1.27.0.
        let end = Date.now.addingTimeInterval(patience)
        while Date.now < end {
            if let place = try? button.snapshot().frame, !place.isEmpty, app.frame.contains(CGPoint(x: place.midX, y: place.midY)) { break }
            usleep(200_000)
        }
        try phone.tap(button, id, timeout: patience)
    }

    /// Taps a kind on the rim of the wheel, which opens on #good'ol, then the middle, which sends it.
    @MainActor private func meToo(_ phone: OuroPhone, _ kind: String, at x: Double, _ y: Double) throws {
        let middle = app.buttons["meToo.drop"].firstMatch
        XCTAssertTrue(middle.waitForExistence(timeout: patience))
        app.descendants(matching: .any)["meToo"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
        let turned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Send it, with \(kind)"), object: middle)
        XCTAssertEqual(XCTWaiter().wait(for: [turned], timeout: patience), .completed, "the wheel didn't turn to \(kind)")
        try tap(phone, "meToo.drop")
    }

    /// Out of first run without a pal.
    @MainActor private func goSolo(_ phone: OuroPhone) throws {
        try tap(phone, "duo.solo")
        try leaveFirstRun(phone)
    }

    /// On iOS 27 first run ends by offering "pooping?", which these walks leave for later.
    @MainActor private func leaveFirstRun(_ phone: OuroPhone) throws {
        let notNow = app.buttons["pooping.notNow"], tabs = app.tabBars.firstMatch
        let end = Date.now.addingTimeInterval(patience)
        while Date.now < end, !notNow.exists, !tabs.exists { usleep(200_000) }
        if notNow.exists { try tap(phone, "pooping.notNow") }
    }

    /// iOS's tab bar can list each tab twice for a moment, and a tap on "the" tab fails then (#824).
    @MainActor private func openTab(_ phone: OuroPhone, _ name: String) throws {
        let tabs = app.tabBars.buttons.matching(NSPredicate(format: "label == %@", name)), end = Date.now.addingTimeInterval(patience)
        while Date.now < end, tabs.count != 1 { usleep(200_000) }
        try phone.tap(app.tabBars.buttons[name], "the \(name) tab", timeout: patience)
    }

    /// Asks scripts/walk-api.mjs until it has an answer.
    private nonisolated static func ask(_ path: String, port: Int, for time: TimeInterval = 180, or problem: String) async throws -> String {
        let address = try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)/\(path)"))
        for _ in 0..<Int(time * 2) {
            let (data, response) = try await URLSession.shared.data(from: address)
            if (response as? HTTPURLResponse)?.statusCode == 200 { return String(decoding: data, as: UTF8.self) }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw XCTestError(.timeoutWhileWaiting, userInfo: [NSLocalizedDescriptionKey: problem])
    }
}
