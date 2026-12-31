import XCTest

/// Issue 577. The same steps on the release with a fix and on the last one without it. It writes down what it saw as FACT
/// lines, and judges nothing itself.
@MainActor final class See577: XCTestCase {
    let app = XCUIApplication(), patience: TimeInterval = 60
    let out = ProcessInfo.processInfo.environment["SEE_OUT"]!, sim = ProcessInfo.processInfo.environment["SEE_SIM"]!
    override func setUp() async throws { continueAfterFailure = false }

    func fact(_ words: String) {
        let line = "FACT \(name.split(separator: " ").last!.dropLast()): \(words)\n"
        print(line)
        let file = FileHandle(forWritingAtPath: "\(out)/facts.txt")!
        file.seekToEndOfFile(); file.write(Data(line.utf8)); try? file.close()
    }
    func shot(_ what: String) {
        let test = name.split(separator: " ").last!.dropLast()
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(out)/\(test)-\(what).png"))
    }
    @discardableResult func ask(_ path: String, port: Int = 8793, for time: TimeInterval = 90) async throws -> String {
        let address = URL(string: "http://127.0.0.1:\(port)/\(path)")!
        let end = Date.now + time
        repeat {
            let (data, response) = try await URLSession.shared.data(from: address)
            let words = String(decoding: data, as: UTF8.self)
            switch (response as? HTTPURLResponse)?.statusCode {
            case 200: return words
            case 500: throw XCTestError(.failureWhileWaiting, userInfo: [NSLocalizedDescriptionKey: "\(path): \(words)"])
            default: try await Task.sleep(for: .milliseconds(400))
            }
        } while Date.now < end
        throw XCTestError(.timeoutWhileWaiting, userInfo: [NSLocalizedDescriptionKey: "\(path) had no answer"])
    }
    func says(_ words: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", words)).firstMatch }
    func still(_ e: XCUIElement) {
        var last: CGRect?
        for _ in 0..<40 { let now = (try? e.snapshot())?.frame; if let now, !now.isEmpty, now == last { return }; last = now; usleep(300_000) }
    }
    func tap(_ e: XCUIElement, _ what: String, scroll: Bool = false) {
        if !e.waitForExistence(timeout: patience) { shot("no-\(what)"); XCTFail("no \(what)") }
        if scroll { for _ in 0..<7 where !e.isHittable { app.swipeUp() } }
        still(e); e.tap()
    }
    func tap(_ id: String, scroll: Bool = false) { tap(app.buttons[id].firstMatch, id, scroll: scroll) }
    func tab(_ name: String) { tap(app.tabBars.buttons[name].firstMatch, "tab \(name)") }
    func launch(_ extra: [String] = []) {
        app.launchArguments = ["-PoopalzAPIBase", "http://127.0.0.1:8792", "-PoopalzReset", "YES"] + extra
        app.launch()
    }
    func signIn(_ name: String, new: Bool) async throws {
        let contact = app.textFields["signin.contact"].firstMatch, start = app.buttons["onboarding.start"].firstMatch
        let end = Date.now + patience
        while Date.now < end, !contact.exists, !start.exists { usleep(300_000) }
        if !contact.exists { tap("onboarding.start") }
        tap(contact, "contact"); contact.typeText("\(name.lowercased())@example.com")
        let before = new ? "" : try await ask("code?to=\(name.lowercased())@example.com", port: 8790)
        tap("signin.send")
        let code = app.textFields["signin.code"].firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: patience), "no place for the code")
        var digits = ""
        for _ in 0..<40 { digits = try await ask("code?to=\(name.lowercased())@example.com", port: 8790); if digits != before { break }; try await Task.sleep(for: .milliseconds(500)) }
        tap(code, "code"); code.typeText(digits)
        if new {
            let field = app.textFields["profile.name"].firstMatch
            tap(field, "name"); field.typeText(name)
            tap("profile.save")
        }
        try await leaveFirstRun()
    }
    func leaveFirstRun() async throws {
        let end = Date.now + 90
        while Date.now < end, !app.tabBars.firstMatch.exists {
            for id in ["onboarding.skipNotify", "duo.solo", "pooping.notNow"] where app.buttons[id].firstMatch.exists && app.buttons[id].firstMatch.isHittable { app.buttons[id].firstMatch.tap(); sleep(1) }
            usleep(400_000)
        }
        XCTAssertTrue(app.tabBars.firstMatch.exists, "never got to the tabs")
    }
    /// Nora on the phone, and Felix, her pal, played through the API.
    func noraAndFelix(_ extra: [String] = []) async throws {
        launch(extra)
        try await signIn("Nora", new: true)
        try await ask("pal?name=Felix&of=Nora")
        XCUIDevice.shared.press(.home); sleep(2); app.activate()
        tab("Pals")
        XCTAssertTrue(says("Felix").waitForExistence(timeout: patience), "Felix isn't in Nora's pals")
        tab("Drop")
    }
    func signOut() {
        tab("Me")
        tap("me.settings"); tap("me.signOut", scroll: true)
        XCTAssertTrue(app.staticTexts["Sign out?"].waitForExistence(timeout: patience)); shot("sign-out-question")
        let yes = app.buttons.matching(NSPredicate(format: "label == 'Sign out' AND identifier != 'me.signOut'")).firstMatch
        tap(yes, "yes, sign out")
        let end = Date.now + patience
        while Date.now < end, app.tabBars.firstMatch.exists { usleep(300_000) }
        XCTAssertFalse(app.tabBars.firstMatch.exists, "still signed in")
        shot("signed-out")
    }
    func openLog() { tab("Me"); tap("me.log", scroll: true) }
    var rows: XCUIElementQuery { app.buttons.matching(identifier: "log.row") }
    func log(_ when: String) {
        sleep(3)
        let labels = rows.allElementsBoundByIndex.map(\.label)
        fact("LOG \(when): \(labels.isEmpty ? "nothing" : labels.joined(separator: " || "))"); shot("log-\(when.replacingOccurrences(of: " ", with: "-"))")
    }
    func feed(_ when: String) async throws { sleep(3); fact("FELIX'S FEED \(when): \(try await ask("feed?name=Felix").replacingOccurrences(of: "\n", with: " || "))") }
    func deleteFirst() {
        tap(rows.firstMatch, "the row"); tap("details.delete", scroll: true); tap(app.buttons["Delete poo"].firstMatch, "Delete poo")
        XCTAssertTrue(app.buttons["details.done"].firstMatch.waitForNonExistence(timeout: patience))
    }

    // MARK: #505, signing out while one is being sent

    func sendAndSignOut(lose: Bool) async throws {
        try await noraAndFelix()
        try await ask("hold"); tap("wheel.drop"); try await ask("holding"); shot("sending")
        signOut()
        try await ask(lose ? "lose" : "release"); sleep(5)
        try await feed("after signing out")
        try await signIn("Nora", new: false)
        sleep(8)
        openLog(); log("after signing back in")
        try await feed("after signing back in")
        fact("POOS ON THE SERVER: \(try await ask("made"))")
    }
    func test505SignOutThenDelete() async throws {
        try await sendAndSignOut(lose: false)
        deleteFirst(); sleep(5); log("after deleting"); try await feed("after deleting")
    }
    /// Another way: the answer never comes at all.
    func test505AnswerLost() async throws {
        try await sendAndSignOut(lose: true)
        deleteFirst(); sleep(5); log("after deleting"); try await feed("after deleting")
    }
    /// Another way: closed and opened again before signing back in.
    func test505ClosedBetween() async throws {
        try await noraAndFelix()
        try await ask("hold"); tap("wheel.drop"); try await ask("holding")
        signOut()
        try await ask("release"); sleep(5)
        app.terminate(); app.launchArguments = ["-PoopalzAPIBase", "http://127.0.0.1:8792"]; app.launch()
        try await signIn("Nora", new: false); sleep(8)
        openLog(); log("after signing back in")
        deleteFirst(); sleep(5); log("after deleting"); try await feed("after deleting")
    }
    /// Your own words, and the next person who signs in on the phone.
    func test505OwnWords() async throws {
        try await noraAndFelix()
        tap("line.text")
        let own = app.textFields["line.own"].firstMatch
        tap(own, "own words"); own.typeText("secret plumbing\n"); sleep(1); shot("own-words")
        try await ask("hold"); tap("wheel.drop"); try await ask("holding")
        signOut()
        try await ask("release"); sleep(5)
        try await signIn("Priya", new: true)
        try await ask("pal?name=Omar&of=Priya")
        XCUIDevice.shared.press(.home); sleep(2); app.activate()
        tab("Pals"); XCTAssertTrue(says("Omar").waitForExistence(timeout: patience)); tab("Drop")
        tap("line.text"); sleep(2); shot("priya-writes")
        let offered = app.buttons.matching(identifier: "line.last").allElementsBoundByIndex.map(\.label)
        fact("PRIYA IS OFFERED: \(offered.isEmpty ? "nothing" : offered.joined(separator: " || "))")
        openLog(); log("Priya's")
    }
    /// What a warning became, signed out before its answer came.
    func test505Warning() async throws {
        try await noraAndFelix()
        tap("wheel.brewing"); tap("brewing.landed"); shot("landing")
        try await ask("hold"); tap("meToo.drop"); try await ask("holding"); shot("landing-sent")
        let me = app.tabBars.buttons["Me"].firstMatch
        guard me.exists, me.isHittable else { fact("no way to Me from the loo while it's being sent"); try await ask("release"); return }
        signOut()
        try await ask("release"); sleep(5)
        try await signIn("Nora", new: false); sleep(8)
        openLog(); log("after signing back in"); try await feed("after signing back in")
        fact("POOS ON THE SERVER: \(try await ask("made"))")
    }

    // MARK: #495, one from earlier, and when it was

    func addOne(daysAgo: Int, pals: Bool = true) {
        tap("log.addEarlier")
        let middle = app.buttons["earlier.drop"].firstMatch
        XCTAssertTrue(middle.waitForExistence(timeout: patience)); still(middle)
        pick(daysAgo: daysAgo, in: app.datePickers["earlier.when"].firstMatch, of: app, patience: patience)
        app.descendants(matching: .any)["earlier"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.41, dy: 0.88)).tap()
        let turned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Add it, with #beer'"), object: middle)
        XCTAssertEqual(XCTWaiter().wait(for: [turned], timeout: patience), .completed, "didn't turn to #beer")
        if !pals {
            let own = app.switches["earlier.pals"].firstMatch
            (own.switches.firstMatch.exists ? own.switches.firstMatch : own).tap(); sleep(1)
            fact("SHOW MY PALS IS \(String(describing: own.value ?? "?"))")
        }
        shot("adding-\(daysAgo)-days-ago"); tap("earlier.drop")
        XCTAssertTrue(middle.waitForNonExistence(timeout: patience))
    }
    func move(daysAgo: Int) {
        tap(rows.firstMatch, "the row")
        pick(daysAgo: daysAgo, in: app.datePickers["details.when"].firstMatch, of: app, patience: patience)
        shot("moving-to-\(daysAgo)"); tap("details.done"); sleep(4)
    }
    func test495Earlier() async throws {
        try await noraAndFelix()
        _ = try await ask("phone/Felix", port: 8790)
        tap("wheel.drop"); tap("celebration.done"); sleep(4)
        fact("FELIX'S PINGS after one sent now: \(try await ask("pings", port: 8790))")
        openLog(); log("after one sent now")
        let add = app.buttons["log.addEarlier"].firstMatch.exists
        fact("THE LOG HAS 'Add one from earlier': \(add)")
        tap(rows.firstMatch, "the row"); sleep(2); shot("how-it-went")
        fact("A POO HAS 'When was it?': \(app.datePickers["details.when"].firstMatch.exists)")
        tap("details.done")
        guard add else { return }
        addOne(daysAgo: 2); log("after adding one"); try await feed("after adding one")
        move(daysAgo: 3); log("after moving the first"); try await feed("after moving the first")
        addOne(daysAgo: 1, pals: false); log("after adding one with pals off"); try await feed("after adding one with pals off")
        // Another way: twice, one after the other.
        move(daysAgo: 2); move(daysAgo: 4); log("after moving one twice"); try await feed("after moving one twice")
        deleteFirst(); sleep(4); log("after deleting the newest"); try await feed("after deleting the newest")
        fact("FELIX'S PINGS at the end: \(try await ask("pings", port: 8790))")
    }
    /// Another way: no signal while adding and moving.
    func test495NoSignal() async throws {
        try await noraAndFelix()
        openLog()
        guard app.buttons["log.addEarlier"].firstMatch.waitForExistence(timeout: 10) else { return fact("THE LOG HAS 'Add one from earlier': false") }
        try await ask("cut"); sleep(3)
        addOne(daysAgo: 1); log("added with no signal"); move(daysAgo: 3); log("moved with no signal"); try await feed("with no signal")
        try await ask("mend"); XCUIDevice.shared.press(.home); sleep(3); app.activate(); sleep(25)
        log("with signal again"); try await feed("with signal again")
        fact("POOS ON THE SERVER: \(try await ask("made"))")
    }

    // MARK: #499 and #508, ideas

    func test499Ideas() async throws {
        launch(["-PoopalzIdeasBoard", "rehearsal"])
        try await signIn("Nora", new: true)
        tab("Me"); sleep(4); shot("me")
        let row = app.buttons["me.ideas"].firstMatch
        for _ in 0..<4 where !row.exists || !row.isHittable { app.swipeUp() }
        fact("ME HAS 'Got an idea?': \(row.exists)"); shot("me-end")
        fact("THE API'S ANSWER TO IDEA NEWS: \(try await ask("news?name=Nora&kind=answer"))")
        for _ in 0..<4 { app.swipeDown() }
        guard row.exists else {
            tap("me.settings"); let tell = says("Tell us something")
            for _ in 0..<7 where !tell.exists || !tell.isHittable { app.swipeUp() }
            fact("SETTINGS HAS 'Tell us something': \(tell.exists)"); return shot("settings-end")
        }
        tap("me.ideas", scroll: true)
        let paper = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Your idea' AND elementType IN %@", [XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue])).firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: patience), "nothing to write on"); shot("board")
        let idea = "a poo wearing a tiny party hat"
        tap(paper, "the paper"); paper.typeText(idea); sleep(2); shot("written")
        fact("IT SAYS WHO SEES IT: \(says("Everyone can see your idea").exists)")
        tap(app.buttons["Send"].firstMatch, "Send", scroll: true)
        XCTAssertTrue(app.staticTexts["Yours"].waitForExistence(timeout: patience), "it isn't under Yours"); shot("sent")
        fact("IT'S UNDER 'Yours': \(says(idea).exists)")
        continueAfterFailure = true
        let waiting = says("You'll usually get an answer in a few minutes."), end = Date.now + 30 * 60, began = Date.now
        var answered = false
        while !answered, Date.now < end {
            tap("bar.back"); sleep(30); tab("Feed"); tab("Me"); sleep(3)
            if says("There's an answer").exists { fact("ME SAYS 'There's an answer'"); shot("me-news") }
            tap("me.ideas", scroll: true); sleep(5)
            answered = !waiting.exists && !says("No answer yet.").exists && says(idea).exists
        }
        fact("ANSWERED: \(answered), after \(Int(Date.now.timeIntervalSince(began) / 60)) minutes"); shot("answer")
        let down = app.buttons["Take it down"].firstMatch
        for back in ["See the other ideas", "Not now"] where !down.exists && app.buttons[back].exists { app.buttons[back].tap(); sleep(2) }
        tap(down, "Take it down", scroll: true)
        fact("TAKEN DOWN: \(app.staticTexts["Yours"].waitForNonExistence(timeout: patience))"); shot("taken-down")
    }
    func test508News() async throws {
        launch(["-PoopalzIdeasBoard", "rehearsal"])
        try await signIn("Nora", new: true)
        _ = try await ask("phone/Nora", port: 8790)
        sleep(3)
        let first = try await ask("news?name=Nora&kind=answer")
        fact("THE API'S ANSWER TO IDEA NEWS: \(first)")
        guard first.hasPrefix("2") else { return }
        // iOS shows no banner until the app may send them.
        tab("Me"); tap("me.settings")
        let off = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'notification' OR label CONTAINS[c] 'ping'")).firstMatch
        if off.waitForExistence(timeout: 10) {
            for _ in 0..<5 where !off.isHittable { app.swipeUp() }
            fact("the button that asks: \(off.label)"); off.tap()
            let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"].firstMatch
            if allow.waitForExistence(timeout: 20) { allow.tap() }
        }
        sleep(2); shot("may-send")
        for (kind, closed) in [("answer", false), ("in", true)] {
            if kind == "in" { fact("SECOND: \(try await ask("news?name=Nora&kind=in"))") }
            if closed { app.terminate() } else { XCUIDevice.shared.press(.home) }
            sleep(2)
            let words = try await ask("banner/\(sim)", port: 8790)
            fact("THE PUSH SAYS: \(words)")
            let ping = XCUIApplication(bundleIdentifier: "com.apple.springboard").descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'idea'")).firstMatch
            guard ping.waitForExistence(timeout: 60) else { fact("NO BANNER for \(kind)"); shot("no-banner-\(kind)"); continue }
            shot("banner-\(kind)"); ping.tap()
            _ = app.wait(for: .runningForeground, timeout: patience); sleep(6); shot("after-the-tap-\(kind)")
            let paper = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Your idea'")).firstMatch
            fact("A TAP ON '\(kind)', app \(closed ? "closed" : "in the background"): the board is open: \(paper.exists), on Me: \(app.tabBars.buttons["Me"].firstMatch.isSelected)")
        }
    }
}
