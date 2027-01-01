p = "PoopalzUITests/FeelUITests.swift"
s = open(p).read(); a = "        guard let start = first.seen.first(where: { $0.key == line })?.frame else {"
assert s.count(a) == 1
open(p, "w").write(s.replace(a, '''        print("FILM \\(line) frames \\(film.frames.count) stalled \\(String(describing: film.stalledAt)) " + film.frames.enumerated().filter { $0.offset % 4 == 0 || $0.offset > film.frames.count - 3 }.map { f in
            let x = f.element.seen.first { $0.key == line }
            return String(format: "%.2f:", f.element.t) + (x.map { "\\(Int($0.frame.minY))+\\(Int($0.frame.height))\\($0.hidden == true ? "h" : "")" } ?? "-")
        }.joined(separator: " "))
''' + a))

s = open(p).read(); b = '        let wheel = app.buttons["Drop"].firstMatch\n'
assert s.count(b) == 1
open(p, "w").write(s.replace(b, b + '''        if ProcessInfo.processInfo.environment["TREE"] != nil {
            _ = wheel.waitForExistence(timeout: 20)
            for line in app.debugDescription.split(separator: "\\n") { print("TREE \\(line)") }
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "after-bye"; shot.lifetime = .keepAlways; add(shot)
        }
'''))
