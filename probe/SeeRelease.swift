import XCTest

/// Throwaway, issue 354. Reports where things are and saves pictures. It judges nothing.
@MainActor
final class SeeRelease: XCTestCase {
    private var app = XCUIApplication()

    private func open(_ extra: [String]) {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES"] + extra
        app.launch()
    }
    private func shot(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name; picture.lifetime = .keepAlways; add(picture)
    }
    private func y(_ e: XCUIElement) -> String { e.exists ? "\(Int(e.frame.minY))-\(Int(e.frame.maxY))" : "none" }

    /// How many points under the top edge aren't the page's colour, in columns that miss the clock and battery.
    private func behindClock() -> String {
        let window = app.windows.firstMatch.frame, small = window.height < 700
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return "?" }
        let scale = CGFloat(image.width) / window.width, bottom = small ? 20 : 48
        return [-45, -20, 0, 20, 45].filter { !small || abs($0) == 45 }.map { dx in
            var px = [UInt8](repeating: 0, count: image.height * 4)
            guard let cut = image.cropping(to: CGRect(x: ((window.midX + CGFloat(dx)) * scale).rounded(), y: 0, width: 1, height: CGFloat(image.height))),
                  let c = CGContext(data: &px, width: 1, height: image.height, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return "?" }
            c.draw(cut, in: CGRect(x: 0, y: 0, width: 1, height: image.height))
            let first = Int(2 * scale)
            let odd = (first..<Int(CGFloat(bottom) * scale)).filter { row in (0..<3).contains { abs(Int(px[row * 4 + $0]) - Int(px[first * 4 + $0])) > 12 } }
            return "\(dx):\(Int(CGFloat(odd.count) / scale))"
        }.joined(separator: " ")
    }
    private func report(_ name: String) {
        sleep(2)
        let keys = app.keyboards.firstMatch
        print("SEE \(name) | title \(y(app.staticTexts["What should your pals call you?"].firstMatch)) name \(y(app.textFields["profile.name"].firstMatch)) switch \(y(app.switches["findable"].firstMatch)) save \(y(app.buttons["profile.save"])) keyboard \(y(keys)) window \(Int(app.windows.firstMatch.frame.height)) | not page colour behind clock, pt per column: \(behindClock())")
        shot(name)
    }
    private func toName(_ contact: String, _ tag: String) -> Bool {
        let start = app.buttons["onboarding.start"]
        guard start.waitForExistence(timeout: patience) else { XCTFail("no start"); return false }
        for _ in 0..<5 where !start.isHittable { app.swipeUp() }
        start.tap()
        let field = app.textFields["signin.contact"].firstMatch
        guard field.waitForExistence(timeout: patience) else { XCTFail("no contact"); return false }
        for _ in 0..<5 where !field.isHittable { app.swipeUp() }
        field.tap(); type(contact, into: field)
        let send = app.buttons["signin.send"]
        for _ in 0..<5 where !send.isHittable { app.swipeUp(velocity: .slow) }
        send.tap()
        let code = app.textFields["signin.code"].firstMatch
        guard code.waitForExistence(timeout: patience) else { XCTFail("no code"); return false }
        code.tap(); code.typeText("123456")
        for n in 1...6 { shot("\(tag)-arriving-\(n)") }
        return app.textFields["profile.name"].firstMatch.waitForExistence(timeout: patience)
    }

    func test1Phone() {
        open([])
        guard toName("(555) 201-0123", "phone") else { return XCTFail("no name page") }
        let keys = app.keyboards.firstMatch, name = app.textFields["profile.name"].firstMatch, title = app.staticTexts["What should your pals call you?"].firstMatch
        _ = keys.waitForExistence(timeout: 30)
        report("a-arrived")
        if !keys.exists { name.tap(); report("a2-tapped-name") }
        type("Ari", into: name)
        _ = app.buttons["profile.suggestion"].waitForExistence(timeout: 60)
        report("b-handle-taken")
        name.typeText(" and a name that is much too long")
        report("c-name-too-long")
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 33))
        report("d-name-short-again")
        let from = title.isHittable ? title : name
        from.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.99)))
        report("e-keyboard-away")
        name.tap()
        report("f-keyboard-back")
        let findable = app.switches["findable"].firstMatch
        findable.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        print("SEE switch is now \(findable.value ?? "?")")
        report("g-switch-off")
        XCUIDevice.shared.press(.home); sleep(2); app.activate()
        report("h-left-and-returned")
        app.textFields["profile.handle"].firstMatch.tap()
        report("i-handle-field")
        app.swipeUp(velocity: .slow); report("j-swiped-up")
    }
    func test2Email() {
        open([])
        guard toName("ari@example.com", "email") else { return XCTFail("no name page") }
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 30)
        report("k-email-arrived")
    }
    func test3BigText() {
        for (tag, size) in [("xxxl", "UICTContentSizeCategoryXXXL"), ("largest", "UICTContentSizeCategoryAccessibilityXXXL")] {
            open(["-UIPreferredContentSizeCategoryName", size])
            guard toName("(555) 201-0123", tag) else { XCTFail("no name page at \(tag)"); continue }
            _ = app.keyboards.firstMatch.waitForExistence(timeout: 30)
            report("l-\(tag)-arrived")
            for n in 1...2 { app.swipeUp(velocity: .slow); report("l-\(tag)-swiped-\(n)") }
        }
    }
    func test4Pals() {
        for (tag, extra) in [("pals", ["-PoopalzSeedPals", "YES"]), ("nopals", []), ("bigtext", ["-PoopalzSeedPals", "YES", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])] {
            open(["-PoopalzSkipOnboarding", "YES", "-PoopalzTab", "pals"] + extra)
            guard app.descendants(matching: .any)["pals.addButton"].firstMatch.waitForExistence(timeout: patience) else { XCTFail("no pals page"); continue }
            sleep(2)
            let lee = app.buttons["Add Lee"].firstMatch, findable = app.switches["findable"].firstMatch, code = app.descendants(matching: .any)["pals.myCode"].firstMatch
            func order(_ step: String) {
                print("SEE \(step) | your code \(y(code)) Lee \(y(lee)) switch \(y(findable)) switch tappable \(findable.exists && findable.isHittable)")
                shot(step)
            }
            order("m-\(tag)-top")
            for n in 1...6 { if findable.exists, findable.isHittable, tag == "nopals" || lee.exists { break }; app.swipeUp(velocity: .slow); sleep(1); order("m-\(tag)-down-\(n)") }
            for n in 1...2 { app.swipeUp(); sleep(1); order("m-\(tag)-end-\(n)") }
        }
    }
}
