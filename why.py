def sub(p, pairs):
    s = open(p).read()
    for a, b in pairs:
        assert s.count(a) == 1, (p, a, s.count(a))
        s = s.replace(a, b)
    open(p, "w").write(s)
sub("Poopalz/Design/TimeAgo.swift", [
    ("{ _ in content(timeAgo(date)) }", '{ _ in let _ = why("words \\(timeAgo(date))"); content(timeAgo(date)) }'),
    ("/// The first minute is \"just now\"", '''nonisolated func why(_ what: String) {
    guard let folder = ProcessInfo.processInfo.environment["OURO_FEEL_RECORD_DIR"] else { return }
    let line = Data(String(format: "%.3f %@\\n", ProcessInfo.processInfo.systemUptime, what).utf8), path = folder + "/why.log"
    if let to = FileHandle(forWritingAtPath: path) { to.seekToEndOfFile(); to.write(line); try? to.close() } else { try? line.write(to: URL(fileURLWithPath: path)) }
}

/// The first minute is "just now"'''),
])
sub("Poopalz/Features/Wheel/WheelScreen.swift", [
    ("        held.wrappedValue = foot\n", '        held.wrappedValue = foot\n        why("send")\n'),
    ("            withAnimation(.smooth, completionCriteria: .removed) {\n", '            why("loo")\n            withAnimation(.smooth, completionCriteria: .removed) {\n'),
    ("                    held.wrappedValue = nil\n", '                    why("release")\n                    held.wrappedValue = nil\n'),
    ("            } completion: {\n", '            } completion: {\n                why("signal")\n'),
])
sub("PoopalzUITests/FeelUITests.swift", [
    ("        request.covered = true\n", "        request.covered = true\n        request.keys.append(\"celebration.done\")\n"),
    ("        send.tap()\n        let sent =", '        try? FileManager.default.removeItem(at: folder.appendingPathComponent("why.log"))\n        send.tap()\n        let sent ='),
    ("        guard let start = first.seen.first(where: { $0.key == line })?.frame else {", '''        print("WHY " + ((try? String(contentsOf: folder.appendingPathComponent("why.log"), encoding: .utf8)) ?? "no log").replacingOccurrences(of: "\\n", with: " | "))
        print("FILM \\(line) " + film.frames.filter { $0.t > 2 }.map { f in
            String(format: "%.2f:", f.t) + f.seen.map { "\\($0.key == line ? "L" : "D")\\(Int($0.frame.minY))\\($0.hidden == true ? "h" : "")" }.joined(separator: ",")
        }.joined(separator: " "))
        guard let start = first.seen.first(where: { $0.key == line })?.frame else {'''),
])
