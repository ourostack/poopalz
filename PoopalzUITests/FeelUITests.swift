import OuroFeel
import OuroFeelCore
import XCTest
import notify

/// Ouro Feel on every main screen, on every pull request that changes the app, so before every TestFlight build. Each
/// test runs one check on every screen; to add a screen, add it to `screens`.
@MainActor
final class FeelUITests: XCTestCase {
    /// What `-PoopalzTab` opens, and what shows once it has.
    private static let screens = [("wheel", "wheel.drop"), ("dropped", "celebration.done"), ("feed", "feed.react"), ("pals", "pals.addButton"), ("me", "me.count"), ("settings", "me.telemetry"), ("pooping", "pooping.try"), ("ideas", "Your idea")]

    private func onEveryScreen(except skipped: Set<String> = [], adding arguments: [String] = [], picture: Bool = false, _ check: (OuroFeel) -> Void) {
        continueAfterFailure = true
        for (tab, landmark) in Self.screens where !skipped.contains(tab) {
            XCTContext.runActivity(named: tab) { _ in
                let app = XCUIApplication()
                app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES",
                                       "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES", "-PoopalzTab", ["dropped": "wheel", "settings": "me", "pooping": "me", "ideas": "me"][tab] ?? tab] + arguments
                app.launch()
                // The loo, which covers the wheel once you've dropped.
                if tab == "dropped" {
                    pressSend(in: app)
                }
                if tab == "settings" {
                    XCTAssertTrue(app.buttons["me.settings"].waitForExistence(timeout: patience), "Me didn't open")
                    // Two seconds or so. A page that rebuilt itself without end took 15 to 278, then opened, and passed (#289).
                    // A slow Mac once took 10.6 (#304), so the limit is where that freeze begins.
                    let tapped = Date()
                    app.buttons["me.settings"].tap()
                    // Not open by now is a longer freeze, or a tap the simulator lost while Poopalz went on answering (#358).
                    guard app.descendants(matching: .any)[landmark].firstMatch.waitForExistence(timeout: patience) else { return XCTFail("Settings didn't open in \(Int(patience)) s") }
                    XCTAssertLessThan(Date().timeIntervalSince(tapped), 15, "Settings froze as it opened")
                }
                if tab == "pooping" {
                    XCTAssertTrue(app.buttons["me.settings"].waitForExistence(timeout: patience), "Me didn't open")
                    app.buttons["me.settings"].tap()
                    XCTAssertTrue(app.buttons["settings.pooping"].waitForExistence(timeout: patience), "Settings has no row for it")
                    waitUntilStill(app.buttons["settings.pooping"])
                    app.buttons["settings.pooping"].tap()
                }
                if tab == "ideas" { openTheIdeaBoard(in: app) }
                XCTAssertTrue(app.descendants(matching: .any)[landmark].firstMatch.waitForExistence(timeout: patience), "\(tab) didn't open")
                // By name alone: on the iPhone Duo's cover the tabs are plain buttons, with no tab bar around them.
                XCTAssertTrue(app.buttons["Me"].firstMatch.waitForExistence(timeout: 10), "\(tab) has no tabs")
                if picture {
                    let shot = XCTAttachment(screenshot: app.screenshot())
                    shot.name = "phone-\(tab)"
                    shot.lifetime = .keepAlways
                    add(shot)
                }
                check(OuroFeel(app))
            }
        }
    }

    func testEverythingSitsInsideTheWindow() { onEveryScreen { $0.expect($0.insideWindow(poses: [.portrait])) } }
    /// Not the wheel or the loo: a drag turns one, and throws a poo in the other, which makes your face hop. That's what
    /// they're for. Their width is `insideWindow`'s to judge.
    func testNothingPansSideways() { onEveryScreen(except: ["wheel", "dropped"]) { $0.expect($0.viewportHolds(poses: [.portrait])) } }
    /// Nothing sits under the clock, the tabs or a floating button (Ari's phone, 2026-12-22), and words are whole, keep a
    /// margin from the sides and are meant for people. An iPhone Duo starts shut, so feel-duo.yml runs this on its
    /// cover; the Duo tour looks at the cover again after folding.
    func testEveryScreenReadsWell() { onEveryScreen(picture: true) { $0.expect($0.look()) } }
    /// The same for sheets at full height, which reach up beside a shut iPhone Duo's clock (anyhoo#1444): one that opens
    /// there and one pulled up to it.
    func testFullHeightSheetsReadWell() {
        continueAfterFailure = true
        func open(_ arguments: [String]) -> XCUIApplication {
            let app = XCUIApplication()
            app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES"] + arguments
            app.launch()
            return app
        }
        func look(_ app: XCUIApplication, at landmark: XCUIElement, _ name: String) {
            guard landmark.waitForExistence(timeout: patience) else { return XCTFail("\(name) didn't open") }
            sleep(1)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "sheet-\(name)"
            shot.lifetime = .keepAlways
            add(shot)
            let feel = OuroFeel(app)
            feel.expect(feel.look())
        }
        func tap(_ app: XCUIApplication, _ id: String) {
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: patience), "no \(id)")
            // A tap lands where the button was when it was found, and a page sliding up can leave that spot before it does.
            waitUntilStill(app.buttons[id])
            app.buttons[id].tap()
        }
        var app = open(["-PoopalzCrowd", "5"])
        pressSend(in: app)
        tap(app, "play.react")
        tap(app, "react.draw")
        look(app, at: app.descendants(matching: .any)["draw.paper"], "drawing")

        app = open(["-PoopalzTab", "me"])
        let sources = app.buttons["me.sources"]
        XCTAssertTrue(sources.waitForExistence(timeout: patience), "Me didn't open")
        for _ in 0..<6 where !sources.isHittable { app.swipeUp() }
        sources.tap()
        let title = app.staticTexts["Where our health facts come from"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: patience), "the sources didn't open")
        let half = title.frame.minY
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.02)))
        sleep(1)
        XCTAssertLessThan(title.frame.minY, half - 100, "the sources weren't pulled up")
        look(app, at: title, "sources")
    }
    /// The note about PostHog, which only somebody who joined before it sees. Once answered, it's gone.
    func testTheNoteAboutPostHogReadsWell() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "feed", "-PoopalzUntold", "YES"]
        app.launch()
        let fine = app.buttons["feed.postHog.ok"]
        XCTAssertTrue(fine.waitForExistence(timeout: patience), "no note")
        waitUntilStill(fine)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "note-posthog"
        shot.lifetime = .keepAlways
        add(shot)
        let feel = OuroFeel(app)
        feel.expect(feel.look())
        fine.tap()
        XCTAssertTrue(fine.waitForNonExistence(timeout: patience), "still there once answered")
    }
    /// The same before you're signed in, up to a sign-in that fails: an error is where a program's own words get out.
    func testFirstRunReadsWell() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzOffline", "YES"]
        app.launch()
        let feel = OuroFeel(app)
        func look(at landmark: String) {
            XCTAssertTrue(app.descendants(matching: .any)[landmark].firstMatch.waitForExistence(timeout: patience), "\(landmark) didn't show")
            sleep(1)
            continueAfterFailure = true
            feel.expect(feel.look())
            continueAfterFailure = false
        }
        look(at: "onboarding.start")
        app.buttons["onboarding.start"].tap()
        look(at: "signin.contact")
        app.textFields["signin.contact"].firstMatch.tap()
        type("ari@example.com", into: app.textFields["signin.contact"].firstMatch)
        app.buttons["signin.send"].tap()
        look(at: "signin.failure")
    }
    /// An iPhone SE keeps 387 points above its keyboard. The name page's question scrolled off the top there, and then the
    /// name's label (#390). A 13 mini's question was cut in half. One text size up it can't all fit, so there the question and the label come before the button.
    func testYourNamePageFitsASmallPhone() throws {
        let larger = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXL"]
        for (arguments, name) in [([], "from scratch"), (["-PoopalzInvited", "YES"], "invited"), (larger, "larger text")] {
            let fits = arguments != larger
            let app = XCUIApplication()
            app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES"] + arguments
            app.launch()
            let window = app.windows.firstMatch.frame, height = window.height
            try XCTSkipIf(height > 820, "only a small iPhone is this short of room")
            // How far the clock comes down. An iPhone Duo's is at the side.
            let clock: CGFloat = window.width > 450 ? 0 : height < 700 ? 20 : 50
            func shoot(_ what: String) {
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = "your-name-\(what)-\(name)"
                shot.lifetime = .keepAlways
                add(shot)
            }
            func meets(_ what: String, _ condition: @escaping () -> Bool) {
                let end = Date(timeIntervalSinceNow: 30)
                while !condition(), Date() < end { usleep(300_000) }
                XCTAssertTrue(condition(), "\(name): \(what)")
            }
            XCTAssertTrue(app.buttons["onboarding.start"].waitForExistence(timeout: patience))
            app.buttons["onboarding.start"].tap()
            let contact = app.textFields["signin.contact"].firstMatch
            XCTAssertTrue(contact.waitForExistence(timeout: patience))
            contact.tap()
            type("(555) 201-0123", into: contact)
            app.buttons["signin.send"].tap()
            let code = app.textFields["signin.code"].firstMatch
            XCTAssertTrue(code.waitForExistence(timeout: patience))
            code.tap()
            code.typeText("123456")

            let field = app.textFields["profile.name"].firstMatch, keys = app.keyboards.firstMatch
            let title = app.staticTexts["What should your pals call you?"].firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: patience))
            XCTAssertTrue(keys.waitForExistence(timeout: patience))
            sleep(2)
            shoot("arrives")
            meets("the question is behind the clock") { title.frame.minY >= clock }
            // The keyboard's frame leaves out the 44 points of suggestions above its keys.
            func reachable() {
                for id in ["profile.save", "findable"] {
                    let control = app.descendants(matching: .any)[id].firstMatch
                    meets("the keyboard covers \(id)") { control.frame.maxY <= keys.frame.minY - 44 }
                }
            }
            if fits { reachable() }
            type("Ari", into: field)
            XCTAssertTrue(app.buttons["profile.suggestion"].waitForExistence(timeout: patience), "@ari is taken")
            sleep(2)
            shoot("taken")
            // The field's frame starts at its label.
            func labelShows() { meets("the name's label is behind the clock") { field.frame.minY >= clock - 1 } }
            labelShows()
            if fits { reachable() }

            // Both fields wrong at once. A handle you've typed in stops following the name, so it stays taken. Touching a word iOS
            // takes for a misspelling can select it, so the handle is typed again from nothing, and the name is too long either way.
            func tapAfterTheWords(_ field: XCUIElement) { field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap() }
            let handle = app.textFields["profile.handle"].firstMatch
            tapAfterTheWords(handle)
            type("x", into: handle)
            handle.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4))
            type("ari", into: handle)
            XCTAssertTrue(app.buttons["profile.suggestion"].waitForExistence(timeout: patience), "@ari is still taken")
            sleep(2)
            shoot("in the handle")
            if fits { reachable() }
            // Most of the name can be off the top here. A touch at the very edge or on the clock misses it, so pull it down
            // first, by the handle's label. The page can glide on after that, even to its question.
            var pulled = false
            func backToTheName() {
                let short = clock + 20 - field.frame.midY
                pulled = short > 10
                if pulled {
                    let label = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
                    // A page only starts to follow a finger after 10 points.
                    label.press(forDuration: 0.1, thenDragTo: label.withOffset(CGVector(dx: 0, dy: short + 10)), withVelocity: .slow, thenHoldForDuration: 0.3)
                    meets("the name didn't come down") { field.frame.midY >= clock + 10 }
                    sleep(1)
                }
                tapAfterTheWords(field)
            }
            // A pull can bring the label into view by itself, so after one, look for the page's own scroll: the label at the top.
            func labelCameBack() {
                labelShows()
                if pulled { meets("the page didn't go to the name's label") { abs(field.frame.minY - clock) <= 2 } }
            }
            backToTheName()
            type("Grande of West Boca Raton", into: field)
            sleep(2)
            shoot("both wrong")
            labelCameBack()
            // And coming back to the name with both showing.
            tapAfterTheWords(handle)
            sleep(2)
            backToTheName()
            sleep(2)
            shoot("back to the name")
            labelCameBack()
        }
    }

    /// The same with the keyboard up, wherever you type: a shut iPhone Duo keeps little room above the keys, and nothing
    /// else looked at these.
    func testTypingReadsWell() {
        continueAfterFailure = true
        func open(_ arguments: [String]) -> XCUIApplication {
            let app = XCUIApplication()
            app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES"] + arguments
            app.launch()
            return app
        }
        func tap(_ app: XCUIApplication, _ id: String) -> Bool {
            let button = app.descendants(matching: .any)[id].firstMatch
            guard button.waitForExistence(timeout: patience) else { XCTFail("no \(id), so what's behind it wasn't checked"); return false }
            button.tap()
            return true
        }
        /// Types, then looks while the keyboard is still up.
        func look(_ app: XCUIApplication, typing words: String, into id: String, _ name: String) {
            let field = app.textFields[id].firstMatch
            guard field.waitForExistence(timeout: patience) else { return XCTFail("\(name) didn't open, so it wasn't checked") }
            field.tap()
            guard app.keyboards.firstMatch.waitForExistence(timeout: patience) else { return XCTFail("\(name): no keyboard, so it wasn't checked") }
            type(words, into: field)
            sleep(1)
            XCTAssertTrue(app.keyboards.firstMatch.exists, "\(name): the keyboard left before the look")
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "typing-\(name)"
            shot.lifetime = .keepAlways
            add(shot)
            let feel = OuroFeel(app)
            feel.expect(feel.look())
        }
        let joined = ["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES", "-PoopalzTab"]
        XCTContext.runActivity(named: "own words") { _ in
            let app = open(joined + ["wheel"])
            if tap(app, "line.text") { look(app, typing: "Avada cadabra", into: "line.own", "own words") }
        }
        XCTContext.runActivity(named: "add a pal") { _ in
            let app = open(joined + ["pals"])
            if tap(app, "pals.addButton") { look(app, typing: "nina4242", into: "pals.code", "add a pal") }
        }
        XCTContext.runActivity(named: "what you had") { _ in
            let app = open(joined + ["me"])
            guard tap(app, "me.log"), tap(app, "log.row") else { return }
            let note = app.textFields["ate.note"].firstMatch
            XCTAssertTrue(app.buttons["details.done"].waitForExistence(timeout: patience), "the details didn't open")
            for _ in 0..<6 where !(note.exists && note.isHittable) { app.swipeUp() }
            look(app, typing: "Curry", into: "ate.note", "what you had")
        }
        XCTContext.runActivity(named: "first run") { _ in
            let app = open([])
            guard tap(app, "onboarding.start") else { return }
            look(app, typing: "(555) 201-0123", into: "signin.contact", "sign in")
            guard tap(app, "signin.send") else { return }
            // Three digits, because the sixth sends it.
            look(app, typing: "123", into: "signin.code", "the code")
            app.textFields["signin.code"].firstMatch.typeText("456")
            look(app, typing: "Nina", into: "profile.name", "your name")
        }
    }
    func testEveryTargetIsBigEnough() { onEveryScreen { $0.expect($0.targetsBigEnough(poses: [.portrait])) } }
    /// The clock and battery stand out from the brown while a page scrolls (Ari's phone, 2026-12-24).
    func testTheClockStaysReadable() { onEveryScreen(except: ["wheel"]) { $0.expect($0.clockStaysReadable()) } }
    /// Ari never wants a popup: nothing opens over the first screen, before signing up or with pals.
    func testNothingOpensUnasked() {
        for signedUp in [[], ["-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES"]] {
            let app = XCUIApplication()
            app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES"] + signedUp
            app.launch()
            let feel = OuroFeel(app)
            feel.expect(feel.nothingOpensUnasked())
        }
    }
    /// A shut iPhone Duo with your pals' newest under the wheel, and Send in its place. The first loo after a launch holds the
    /// app for a moment, which can hide a jump, so a tap on that pal's push opens theirs first.
    private func readyToSend(_ extra: [String] = []) -> (app: XCUIApplication, send: XCUIElement) {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES",
                               "-PoopalzTab", "wheel", "-PoopalzPosture", "closed", "-PoopalzTapNewest", "YES"] + extra
        app.launchEnvironment = OuroFeel.injectedRecorderEnvironment ?? [:]
        app.launch()
        let bye = app.buttons["visit.done"]
        XCTAssertTrue(bye.waitForExistence(timeout: patience), "The pal's loo didn't open")
        waitUntilStill(bye)
        bye.tap()
        XCTAssertTrue(bye.waitForNonExistence(timeout: patience), "Stuck in the pal's loo")
        // "Bye!" leaves you in The Toilet.
        let wheel = app.buttons["Drop"].firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: patience), "No way back to the wheel")
        waitUntilStill(wheel)
        wheel.tap()
        let send = sendInItsPlace(in: app), newest = app.buttons["cover.newest"].firstMatch
        XCTAssertTrue(newest.waitForExistence(timeout: patience), "Your pals' newest didn't show")
        XCTAssertFalse(newest.label.hasPrefix("You "), "That's yours, not a pal's: \(newest.label)")
        return (app, send)
    }
    /// Nothing on the page jumps and comes back as you send, on a shut iPhone Duo. A line that was there for a moment once
    /// pushed your pals' newest down (#285). Your poo moves about here as he does for you: with him held in a pose, the check
    /// missed that jump.
    func testNothingJumpsAsYouSend() {
        let send = { [self] in
            let (app, send) = readyToSend()
            let result = OuroFeel(app).nothingJumpsAndComesBack { send.tap() }
            XCTAssertTrue(app.buttons["celebration.done"].firstMatch.waitForExistence(timeout: patience), "Nothing was sent")
            return result
        }
        var result = send(), tries = 1
        // A busy Mac can still hold the app long enough to hide what the check looks for.
        while tries < 3, !result.passed, result.detections.isEmpty { (result, tries) = (send(), tries + 1) }
        OuroFeel(XCUIApplication()).expect(result)
    }
    private enum Stay { case stayed, moved(String), unseen(String) }
    /// Films every frame from the tap on Send, and says whether `line` kept its place until the loo had covered it. The
    /// check above only follows what's still there at the end, so it can't see a line that leaves.
    private func stay(_ line: String, in app: XCUIApplication, sending send: XCUIElement) -> Stay {
        var request = FeelRecording.Request(keys: [line])
        request.covered = true
        let folder = OuroFeel.recordDirectory
        func file(_ name: String) -> Bool {
            let end = Date(timeIntervalSinceNow: 30), path = folder.appendingPathComponent(name).path
            while !FileManager.default.fileExists(atPath: path) {
                guard Date() < end else { return false }
                usleep(20_000)
            }
            return true
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(request).write(to: folder.appendingPathComponent(FeelRecording.requestFile), options: .atomic)
        FeelClock.darwinNotification(FeelRecording.startNotification)()
        guard file(FeelRecording.recordingFile(request.id)) else { return .unseen("the film never started") }
        send.tap()
        let sent = app.buttons["celebration.done"].firstMatch.waitForExistence(timeout: patience)
        // It's there as the loo sets off. The film ends soon after it's told to stop, and has to see the line covered.
        sleep(2)
        FeelClock.darwinNotification(FeelRecording.stopNotification)()
        XCTAssertTrue(sent, "Nothing was sent")
        guard file(FeelRecording.filmFile(request.id)),
              let data = try? Data(contentsOf: folder.appendingPathComponent(FeelRecording.filmFile(request.id))),
              let film = try? JSONDecoder().decode(FeelFilm.self, from: data), let first = film.frames.first else { return .unseen("no film came") }
        guard let start = first.seen.first(where: { $0.key == line })?.frame else { return .unseen("it wasn't in the first frame") }
        for frame in film.frames {
            let at = String(format: "%.2f s after the film began", frame.t)
            guard let now = frame.seen.first(where: { $0.key == line }) else { return .moved("\(line) left \(at)") }
            if now.hidden == true { return .stayed }
            guard abs(now.frame.minY - start.minY) <= 1, abs(now.frame.height - start.height) <= 1 else {
                return .moved("\(line) went from \(start) to \(now.frame) \(at)")
            }
        }
        return .unseen("the film ended before the loo had covered it")
    }
    /// What's under Send stays where it is as you send, until the loo has covered it: your pals' newest, with a signal or without,
    /// or "How was the … one?" about your last.
    func testWhatsUnderSendStaysAsYouSend() {
        let sends: [(name: String, line: String, extra: [String])] = [
            ("the first", "cover.newest", []), ("another", "wheel.howWasIt", []), ("one with no signal", "cover.newest", ["-PoopalzFailDrops", "1"]),
        ]
        for (name, line, extra) in sends {
            var result = Stay.unseen("not tried"), tries = 0
            // Not seeing it isn't it moving, and a busy Mac can miss it.
            while case .unseen = result, tries < 3 {
                let (app, first) = readyToSend(extra)
                var send = first
                if line == "wheel.howWasIt" {
                    send.tap()
                    let flush = app.buttons["celebration.done"].firstMatch
                    XCTAssertTrue(flush.waitForExistence(timeout: patience), "Nothing was sent")
                    waitUntilStill(flush)
                    flush.tap()
                    XCTAssertTrue(flush.waitForNonExistence(timeout: patience), "Stuck in your loo")
                    XCTAssertTrue(app.buttons[line].firstMatch.waitForExistence(timeout: patience), "It didn't ask how that was")
                    send = sendInItsPlace(in: app)
                }
                (result, tries) = (stay(line, in: app, sending: send), tries + 1)
            }
            switch result {
            case .stayed: break
            case let .moved(how): XCTFail("As you sent \(name): \(how)")
            case let .unseen(why): XCTFail("Couldn't look as you sent \(name), so nothing is known: \(why)")
            }
        }
    }
    /// Before the server has answered, on a first launch and on one that remembers the last.
    func testItSaysOnlyWhatItKnows() {
        continueAfterFailure = true
        for (tab, answer) in [("feed", "feed.react"), ("pals", "pals.more"), ("wheel", "")] {
            for (when, kept) in [("a first launch", ["-PoopalzReset", "YES"]), ("a remembered launch", [])] {
                XCTContext.runActivity(named: "\(tab), \(when)") { _ in
                    let app = XCUIApplication()
                    app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", tab, "-PoopalzHoldAnswers", "YES"] + kept
                    app.launch()
                    XCTAssertTrue(app.buttons["Me"].firstMatch.waitForExistence(timeout: patience), "\(tab) didn't open")
                    XCTAssertFalse(app.staticTexts["Pooping is better with pals"].exists, "it says you have no pals before it knows")
                    let feel = OuroFeel(app)
                    let known = feel.record(feel.saysOnlyWhatItKnows(when: "\(tab), \(when)") {
                        // A remembered launch draws its saved pals before any answer, so the app says when it let them go.
                        let went = XCTDarwinNotificationExpectation(notificationName: "com.poopalz.answersWent")
                        notify_post("com.poopalz.letAnswersGo")
                        guard XCTWaiter().wait(for: [went], timeout: patience) == .completed else { return false }
                        return answer.isEmpty || app.descendants(matching: .any)[answer].firstMatch.waitForExistence(timeout: patience)
                    }, name: "says only what it knows, \(tab), \(when)")
                    // Whoever reads the report judges what it finds, but it has to have looked.
                    XCTAssertFalse(known.findings.contains(where: \.unchecked), known.text)
                    print("FEEL: \(tab), \(when), says only what it knows: \(known.text)")
                }
            }
        }
    }
    /// Changing your mind halfway never makes anything jump: the reactions put away as they fan out go back from where they are.
    func testMovementsCarryOn() {
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "feed"]
        app.launchEnvironment = OuroFeel.injectedRecorderEnvironment ?? [:]
        app.launch()
        let react = app.buttons["feed.react"].firstMatch
        XCTAssertTrue(react.waitForExistence(timeout: patience), "the feed didn't open")
        let feel = OuroFeel(app)
        feel.expect(feel.keepsMoving("react.Raised hands", whenPressing: "Close reactions") { react.tap() })
    }
    /// The wheel's poo moves from one kind to the next (Ari's phone, 2026-12-29: he was one kind in this frame and another in the
    /// next). The other tabs have no picture that becomes another.
    func testOnePictureMovesOnToTheNext() {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzTab", "wheel"]
        app.launchEnvironment = OuroFeel.injectedRecorderEnvironment ?? [:]
        app.launch()
        let feel = OuroFeel(app), wheel = app.otherElements["wheel"].firstMatch
        guard app.buttons["wheel.drop"].waitForExistence(timeout: patience) else { return XCTFail("the wheel didn't open, so it wasn't checked") }
        sleep(3)
        XCTContext.runActivity(named: "turned by itself") { _ in feel.expect(feel.picturesMoveOn()) }
        for side in [0.11, 0.89] {
            XCTContext.runActivity(named: "turned by a tap, \(side)") { _ in
                // He fidgets, so the film alone can't say that the wheel turned.
                let kind = wheel.value as? String
                feel.expect(feel.picturesMoveOn(takes: 3) { wheel.coordinate(withNormalizedOffset: CGVector(dx: side, dy: 0.5)).tap() })
                XCTAssertNotEqual(wheel.value as? String, kind, "the tap didn't turn the wheel, so nothing was checked")
            }
        }
    }
    /// Watches once the app has finished fading in from launch, which a slow simulator can stretch (CI run 51278071219). A
    /// screen that never settles is watched all the same, and fails.
    ///
    /// Your poo in the wheel fidgets, as he's meant to, so here he holds a pose: this is about everything around him.
    func testNothingMovesAtRest() {
        onEveryScreen(adding: ["-PoopalzLine", "0"]) { feel in
            var tries = 0
            while tries < 5, !feel.stillWhileIdle(for: 1, poses: [.portrait]).passed { tries += 1 }
            feel.expect(feel.stillWhileIdle(poses: [.portrait]))
        }
    }
}
