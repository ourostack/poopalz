import XCTest

/// Walks the set-up as a person would, with a picture and the screen's words at every step. Never merged.
@MainActor
final class PoopingProbe: XCTestCase {
    let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
    let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let app = XCUIApplication()
    var count = 0

    func see(_ name: String, _ of: XCUIApplication? = nil) {
        count += 1
        let label = String(format: "%02d-%@", count, name)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = label; shot.lifetime = .keepAlways; add(shot)
        let words = XCTAttachment(string: (of ?? app).debugDescription); words.name = label + "-words"; words.lifetime = .keepAlways; add(words)
        print("PROBE \(label)")
    }
    @discardableResult func tap(_ e: XCUIElement, _ what: String, wait: TimeInterval = 40) -> Bool {
        guard e.waitForExistence(timeout: wait) else { print("PROBE no \(what)"); return false }
        if e.isHittable { e.tap() } else { e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        print("PROBE tapped \(what)"); sleep(3); return true
    }
    func find(_ a: XCUIApplication, _ words: String) -> XCUIElement {
        a.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] %@", words)).firstMatch
    }
    func start(_ extra: [String] = []) {
        continueAfterFailure = true
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzPings", "real", "-PoopalzTab", "me", "-PoopalzNow", "2026-12-28T10:00:00Z"] + extra
        app.launch()
        tap(app.buttons["me.settings"], "settings", wait: 180); see("settings")
        tap(app.buttons["settings.pooping"], "pooping row"); see("page")
    }
    func pings() {
        if app.buttons["pooping.pings"].exists {
            tap(app.buttons["pooping.pings"], "turn on pings"); see("ask-pings", board)
            tap(board.buttons["Allow"], "Allow pings"); see("page-with-pings")
        }
    }
    func banner(_ name: String, wait: TimeInterval = 12) -> Bool {
        let b = board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'pooping?' AND (identifier == 'NotificationShortLookView' OR label CONTAINS[c] 'Tap to open')")).firstMatch
        let there = b.waitForExistence(timeout: wait); see(name + (there ? "-shows" : "-quiet"), board); print("PROBE \(name) \(there ? "SHOWS" : "QUIET")"); return there
    }

    func testReadyMade() {
        start(); pings()
        tap(app.buttons["pooping.try"], "try it"); _ = banner("try")
        app.swipeUp(); see("page-lower")
        tap(app.buttons["pooping.add"], "add"); sleep(8); see("shortcuts-opened", shortcuts)
        for w in ["Continue", "Not Now", "OK"] where find(shortcuts, w).exists { tap(find(shortcuts, w), w); see("after-\(w)", shortcuts) }
        tap(find(shortcuts, "Set Up Shortcut"), "Set Up Shortcut"); see("set-up", shortcuts)
        let flip = shortcuts.switches.firstMatch
        if flip.waitForExistence(timeout: 30) { flip.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap(); sleep(3) }
        print("PROBE switch is \(flip.exists ? "\(flip.value ?? "?")" : "gone")"); see("switched", shortcuts)
        tap(find(shortcuts, "Add Shortcut"), "Add Shortcut"); sleep(3); see("added", shortcuts)
        if find(shortcuts, "Skip Setup").exists { print("PROBE still on set-up") }
        shortcuts.terminate(); shortcuts.launch(); sleep(5); see("library", shortcuts)
        tap(shortcuts.buttons["BackButton"].firstMatch, "back to Library", wait: 8); see("library-root", shortcuts)
        tap(find(shortcuts, "Automation"), "Automation tab"); see("automations", shortcuts)
        tap(shortcuts.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'Instagram' OR label CONTAINS[c] 'is opened' OR label CONTAINS[c] 'any of'")).firstMatch, "the automation", wait: 8); see("automation-open", shortcuts)
        app.activate(); sleep(2); see("app-again")
        tap(app.buttons["pooping.run"], "run once"); sleep(5); see("run-once", shortcuts)
        let allow = board.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 90) { see("allow", board); allow.tap(); print("PROBE allowed") } else { print("PROBE no Allow") }
        _ = banner("run-once"); sleep(4); app.activate(); sleep(2); see("page-after-run")
        print("PROBE result \(app.staticTexts["pooping.result"].exists ? app.staticTexts["pooping.result"].label : "none")")
        rules()
    }

    func iCloud(_ way: String) {
        try? FileManager.default.removeItem(atPath: "/tmp/icloud-done")
        FileManager.default.createFile(atPath: "/tmp/icloud-\(way)", contents: nil)
        let end = Date(timeIntervalSinceNow: 30)
        while Date() < end, !FileManager.default.fileExists(atPath: "/tmp/icloud-done") { usleep(200_000) }
        print("PROBE iCloud \(way) \(FileManager.default.fileExists(atPath: "/tmp/icloud-done"))"); sleep(5)
    }
    func inIt() -> Bool { find(shortcuts, "Set Up Shortcut").waitForExistence(timeout: 30) }
    /// The small arrow under "Can't connect to the Gallery.": the first button below those words.
    func arrow() {
        let words = shortcuts.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'connect'")).firstMatch
        let all = shortcuts.buttons.allElementsBoundByIndex
        print("PROBE words \(words.exists ? words.label + " \(words.frame)" : "none"), buttons \(all.map { "[\($0.label)|\($0.identifier)|\($0.frame)]" })")
        guard words.exists else { return }
        let below = all.filter { $0.frame.minY >= words.frame.midY && $0.frame.midX > 0 }.min { $0.frame.minY < $1.frame.minY }
        if let below { print("PROBE arrow is \(below.label)"); below.tap() } else {
            let w = shortcuts.windows.firstMatch
            print("PROBE arrow by place"); w.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: words.frame.midX, dy: words.frame.maxY + 30)).tap()
        }
        sleep(4)
    }
    func cutOff() {
        start(); pings(); app.swipeUp(); see("page-lower"); iCloud("down")
        tap(app.buttons["pooping.add"], "add, down"); sleep(4); see("down-soon", shortcuts); sleep(20); see("down-later", shortcuts)
    }
    /// The arrow with iCloud still down, then once it's back.
    func testArrow() {
        cutOff(); arrow(); see("down-arrow", shortcuts); iCloud("up")
        for n in 1...4 { arrow(); let there = inIt(); print("PROBE arrow up \(n) \(there)"); see("arrow-up-\(n)-\(there)", shortcuts); if there { break } }
    }
    /// Back in Poopalz and "Add it in Shortcuts" again, with the empty sheet left up.
    func testAgain() {
        cutOff(); app.activate(); sleep(3); see("page-after"); iCloud("up")
        for n in 1...4 {
            tap(app.buttons["pooping.add"], "add, up \(n)"); let there = inIt()
            print("PROBE again \(n) \(there)"); see("again-\(n)-\(there)", shortcuts); if there { break }
            app.activate(); sleep(3)
        }
    }

    /// Without the shortcut, "Run it once" has to say so.
    func testWithoutIt() {
        start(); pings(); app.swipeUp()
        tap(app.buttons["pooping.run"], "run without it"); see("run-without-it", shortcuts)
        let said = app.staticTexts["pooping.result"].waitForExistence(timeout: 30); see("said-so-\(said)")
    }

    /// A tap has to reach the wheel with a finished loo still up.
    func testOldLoo() {
        start(); pings(); tap(app.buttons["pooping.try"], "try it"); _ = banner("first")
        app.terminate(); app.launchArguments = app.launchArguments.filter { $0 != "-PoopalzReset" } ; app.launch()
        app.tabBars.buttons.firstMatch.tap(); sleep(3); see("wheel")
        tap(app.buttons["wheel.drop"], "drop"); sleep(6); see("old-loo")
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Me'")).firstMatch, "Me"); see("me")
        tap(app.buttons["me.settings"], "settings"); tap(app.buttons["settings.pooping"], "row")
        tap(app.buttons["pooping.try"], "try again")
        let b = board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'Tap to open'")).firstMatch
        if b.waitForExistence(timeout: 12) { b.tap() }
        let ready = app.buttons["wheel.drop"].waitForExistence(timeout: 20) && app.buttons["wheel.drop"].isHittable; see("wheel-again-\(ready)")
    }

    /// Runs it from Shortcuts as the automation would, with Poopalz alive behind it, and says when the question came.
    func rules() {
        for n in 1...3 {
            XCUIApplication(bundleIdentifier: "com.apple.mobilesafari").activate(); sleep(3)
            let start = Date()
            print("PROBE run \(n) at \(start), Poopalz is \(app.state.rawValue)")
            XCUIDevice.shared.system.open(URL(string: "shortcuts://run-shortcut?name=pooping%3F")!)
            let question = board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Tap to open")).firstMatch
            var came: Double?
            while came == nil, Date().timeIntervalSince(start) < 75 {
                if board.buttons["Allow"].firstMatch.exists { print("PROBE asked to allow"); board.buttons["Allow"].firstMatch.tap() }
                if question.exists { came = Date().timeIntervalSince(start) }
            }
            print("PROBE run \(n) question \(came.map { String($0) } ?? "never") Poopalz is \(app.state.rawValue)")
            see("rule-run-\(n)-" + (came == nil ? "quiet" : "shows"), board)
            sleep(8)
        }
    }

    func testByHand() {
        start(); pings()
        tap(app.buttons["pooping.try"], "try it"); _ = banner("try")
        app.swipeUp(); see("page-lower")
        tap(app.buttons["pooping.open"], "open Shortcuts"); sleep(8); see("shortcuts-opened", shortcuts)
        func search(_ words: String) {
            let field = shortcuts.searchFields.allElementsBoundByIndex.last ?? shortcuts.searchFields.firstMatch
            guard tap(field, "search", wait: 8) else { return }
            if find(shortcuts, "Continue").waitForExistence(timeout: 4) { tap(find(shortcuts, "Continue"), "keyboard card") }
            field.typeText(words); sleep(4); see("searched-\(words)", shortcuts)
        }
        func upToNext() {
            for w in ["Continue", "Not Now", "OK"] where find(shortcuts, w).exists { tap(find(shortcuts, w), w); see("after-\(w)", shortcuts) }
            tap(find(shortcuts, "Automation"), "Automation tab"); see("automation-tab", shortcuts)
            if !tap(find(shortcuts, "New Automation"), "New Automation", wait: 8) { tap(shortcuts.navigationBars.buttons.firstMatch, "+") }; see("new", shortcuts)
            let appRow = shortcuts.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] 'App' OR label BEGINSWITH 'App,'")).firstMatch
            for _ in 0..<4 where !(appRow.exists && appRow.isHittable) { shortcuts.swipeUp() }
            tap(appRow, "App"); see("app-trigger", shortcuts)
            tap(find(shortcuts, "Choose"), "Choose"); see("choose", shortcuts)
            tap(find(shortcuts, "Maps"), "an app"); tap(find(shortcuts, "Done"), "Done"); see("chosen", shortcuts)
            tap(find(shortcuts, "Run Immediately"), "Run Immediately"); see("immediately", shortcuts)
            tap(find(shortcuts, "Next"), "Next"); see("next", shortcuts)
            for _ in 0..<5 { shortcuts.swipeUp() }; see("next-lower", shortcuts)
            for _ in 0..<7 { shortcuts.swipeDown() }
        }
        // Taps an action after Next and says whether Shortcuts took it. The others are controls.
        func pick(_ start: String, _ name: String) -> Bool {
            let e = shortcuts.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH[c] %@", start)).firstMatch
            guard tap(e, name, wait: 8) else { see("no-\(name)", shortcuts); return false }
            sleep(4); see("picked-\(name)", shortcuts)
            let wrong = shortcuts.alerts.firstMatch.exists || find(shortcuts, "Something went wrong. Please try again.").exists
            print("PROBE \(name): \(wrong ? "WENT WRONG" : "taken")")
            if wrong { tap(find(shortcuts, "OK"), "OK") }
            return !wrong
        }
        let ask = shortcuts.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH[c] 'Ask If I'")).firstMatch
        // iOS lists a new app's actions a minute or so after it lands, and Shortcuts reads the list as it opens.
        for round in 1...3 {
            upToNext(); search("Poopalz")
            let listed = ask.waitForExistence(timeout: 10); print("PROBE round \(round) listed \(listed)")
            if listed || round == 3 { break }
            shortcuts.terminate(); sleep(75); shortcuts.launch(); sleep(5)
        }
        var took = false
        for n in 1...3 where !took { took = pick("Ask If I", "ask-\(n)"); if !took { sleep(5) } }
        if !took { took = pick("Drop One", "drop-one") }
        if !took {
            if find(shortcuts, "Clear text").exists { tap(find(shortcuts, "Clear text"), "clear") }
            shortcuts.typeText("Files"); sleep(4); see("searched-Files", shortcuts)
            took = pick("Scan Document", "apples-own")
        }
        if !took {
            if find(shortcuts, "close").exists { tap(find(shortcuts, "close"), "close search") }
            for _ in 0..<4 { shortcuts.swipeDown() }
            took = pick("Create New Shortcut", "new-shortcut")
            search("Poopalz"); _ = pick("Ask If I", "ask-in-new-shortcut")
        }
        for w in ["Done", "checkmark", "Save"] where find(shortcuts, w).exists { print("PROBE needed one more: \(w)"); tap(find(shortcuts, w), w); break }
        see("finished", shortcuts)
        shortcuts.terminate(); shortcuts.launch(); sleep(4); tap(find(shortcuts, "Automation"), "Automation tab"); see("automations", shortcuts)
        let maps = XCUIApplication(bundleIdentifier: "com.apple.Maps")
        for n in 1...2 {
            maps.launch()
            for w in ["Don\u{2019}t Allow", "Not Now", "Don\u{2019}t Allow"] { for a in [board, maps] where a.buttons[w].firstMatch.waitForExistence(timeout: 3) { a.buttons[w].firstMatch.tap() } }
            if n == 1 { maps.terminate(); sleep(2); maps.launch() }
            if board.buttons["Allow"].firstMatch.waitForExistence(timeout: 8) { see("allow-\(n)", board); board.buttons["Allow"].firstMatch.tap() }
            let shown = banner("opened-maps-\(n)", wait: 25); print("PROBE maps \(n) shown \(shown)"); maps.terminate(); sleep(2)
        }
    }

    /// One tap on "pooping?" has to clear Apple's sheets. The link is what that tap opens.
    func testSheetsPhone() { sheets([]) }
    func testSheetsTall() { sheets(["-PoopalzPosture", "tall"]) }

    func sheets(_ posture: [String]) {
        continueAfterFailure = true
        func pid() -> String { String(app.debugDescription.firstMatch(of: #/pid: \d+/#)?.output ?? "?") }
        func text(_ words: String) -> XCUIElement { app.staticTexts[words].firstMatch }
        func on(_ page: String) {
            app.terminate()
            app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzSeedLog", "YES", "-PoopalzTab", page] + posture
            app.launch(); sleep(5)
            let turn = app.buttons["page.\(page)"]; if turn.exists { turn.tap(); sleep(2) }
        }
        func reach(_ e: XCUIElement, _ what: String) {
            _ = e.waitForExistence(timeout: 60)
            let w = app.windows.firstMatch
            for _ in 0..<12 where !(e.exists && e.isHittable) { w.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.85)).press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.6))) }
            tap(e, what)
        }
        func ask(_ name: String) {
            sleep(4); see(name + "-up"); let before = pid()
            app.open(URL(string: "poopalz://drop")!); sleep(6)
            let drop = app.buttons["wheel.drop"].firstMatch
            let ready = drop.waitForExistence(timeout: 20) && drop.isHittable
            see("\(name)-then-wheel-\(ready)"); print("PROBE \(name) ready \(ready), same app \(before == pid())")
        }
        on("pals"); reach(app.buttons["invite.text"].firstMatch, "pick pals"); _ = text("Anna Haro").waitForExistence(timeout: 60); ask("contacts")
        on("pals"); reach(app.buttons["invite.share"].firstMatch, "share my link"); ask("share")
        on("me"); reach(app.buttons["Export my log"].firstMatch, "export"); tap(app.buttons["Share PDF"].firstMatch, "Share PDF"); ask("export-share")
        on("pals"); reach(app.buttons["invite.text"].firstMatch, "pick pals"); tap(text("Anna Haro"), "Anna"); tap(text("Kate Bell"), "Kate"); tap(app.buttons["Done"].firstMatch, "Done")
        _ = app.buttons["Add Kate"].firstMatch.waitForExistence(timeout: 60); ask("picks")
    }
}
