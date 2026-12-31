/// Whose the visitor is, and since when. It goes over him and never over yours, whatever yours is doing.
extension Show {
    static let outline = Stroke(color: Color(0, 0.47), width: 3)
    /// A name's size, and the least anybody can read, on a wheel with this many points to each of the show's hundred.
    static func big(_ points: Double) -> Double { max(13, small(points) * 11.5 / 10.5) }
    private static func small(_ points: Double) -> Double { max(11, 10.5 / 0.94 / max(points, 0.3)) }

    /// How wide these letters are in Avenir Next Heavy, a hundred to its size. Anything not in here is as wide as they get.
    static func width(_ text: some StringProtocol) -> Double {
        text.reduce(0) { sum, letter in
            sum + Double(widths[letter] ?? (letter.unicodeScalars.first?.properties.isEmojiPresentation == true ? 130 : 110))
        }
    }
    private static let widths: [Character: Int] = {
        var all: [Character: Int] = [:]
        for (letters, width) in [(" ", 25), ("'’-il", 34), (".,Ij", 37), ("ft", 42), ("r", 45), ("sc", 53), ("zaETJLF", 60), ("vyeéèouüöøáàäåS", 66), ("hknñxZPbdpqB", 69),
                                 ("gCR0123456789", 71), ("ßVY", 74), ("GKAUDNÉ", 79), ("HXOQÖÜ", 86), ("wm", 98), ("MW", 108)] {
            for letter in letters { all[letter] = width }
        }
        return all
    }()

    /// Hidden while they're too busy to be read about.
    func isBusy(_ a: Actor) -> Bool { [.slap, .panic, .run, .tumble, .jump].contains(a.doing.act) }
    /// Whatever he shouts goes where his name is, so that makes way.
    func hush(_ a: Actor, _ t: Double) -> Double {
        heardNow.filter { $0.who == a.who && t >= $0.at }.map { t < $0.at + 1 ? $0.isMore ? 0 : 1 - Self.ease((t - $0.at) / 0.12) : Self.ease((t - $0.at - 1) / 0.2) }.min() ?? 1
    }
    /// If there's room for a name: a visitor who isn't up to something, and yours not about to throw himself about.
    var names: Bool { guest.map { !isBusy($0) && !isHeavy && ![.dance, .bump, .nudge].contains(me.doing.act) } ?? false }

    func label(_ g: Actor, _ t: Double, _ items: inout [Item], _ points: Double) {
        let isOut = tagged(t) * hush(g, t) * Self.clamp((t - g.came - 0.7) * 4, 0, 1)
        guard isOut > 0 else { return }
        let big = Self.big(points), small = Self.small(points), row = Self.clamp((g.build.floats ? 49 : 62) - g.build.size * 1.16 - 12 * big / 13, -46, -20)
        // Between the window's edge and where his hand hangs.
        func edge(_ y: Double) -> Double { let high = abs(y - 15) + 9; return -max(0, 104 * 104 - high * high).squareRoot() + 2 }
        let wall = -13.5
        func half(_ words: String, _ size: Double) -> Double { Self.width(words) / 100 * size * 0.94 / 2 }
        // The whole name if it can be read, without its emoji if need be, as he's standing there, and then without its end.
        // It stays put while he bobs, so it's always the same words.
        let room = (wall - edge(row)) / 2
        var name = g.name + "’s " + g.kind.emoji, size = big
        if half(name, small) > room { name = g.name + "’s" }
        var letters = g.name[...]
        while half(name, small) > room, letters.count > 1 { letters = letters.dropLast(); name = letters + "…’s" }
        if half(name, size) > room { size *= room / half(name, size) }
        var lines = [(id: "", words: name, size: size, y: row)]
        let under = row + big
        let fits = (wall - edge(row + big)) / 2 / half(g.brief, small)
        if !g.brief.isEmpty, fits > 0.94 { lines.append((".when", g.brief, small * min(1, fits), under)) }
        let left = lines.map { edge($0.y) + half($0.words, $0.size) }.max()!, right = lines.map { wall - half($0.words, $0.size) }.min()!
        // He throws his arms about, or gets pulled. It's gone before he touches it, unless he's only just fading in there.
        let mine = figures(me, t).map { (id: $0.who.rawValue + $0.layer + ".", faint: 1 - 3 * $0.opacity) }
        for one in places(g, t, { Point(min(max($0.x - 6, left), right), 0) }) {
            // Behind yours, he isn't anywhere to be named.
            var seen = min(isOut * Self.clamp((one.s.x + 104) / 8, 0, 1), Self.clamp((-20 - one.s.x) / 12, 0, 1))
            let x = one.at.x
            for line in lines {
                let end = Self.stage(Point(x + half(line.words, line.size) + 1.5, 0)).x, middle = Self.stage(Point(0, line.y)).y, high = line.size * 0.47 + 1.5
                for him in mine { seen = min(seen, max(him.faint, Self.clamp((Self.reach(items, him.id, middle - high, middle + high) - end - 1) / 3, 0, 1))) }
            }
            seen *= one.part
            guard seen > 0 else { continue }
            for line in lines {
                items.append(.text(Text(id: "tag" + one.layer + line.id, text: line.words, size: line.size * 0.94, color: Color(0xFFFFFF), outline: Self.outline, transform: Self.stage * .move(x, line.y), opacity: seen)))
            }
        }
    }

    /// Where words of his go, for each way he's to be seen standing, and how much of them goes there. The ways that would put them in
    /// the same place count as one.
    func places(_ a: Actor, _ t: Double, _ at: (Stance) -> Point) -> [(layer: String, s: Stance, at: Point, part: Double)] {
        let layers = stance(a, t).layers, all = layers.reduce(0) { $0 + $1.opacity }
        var out: [(layer: String, s: Stance, at: Point, part: Double)] = []
        for (i, s) in layers.enumerated().reversed() {
            let part = all > 0.001 ? s.opacity / all : i == layers.count - 1 ? 1 : 0, p = at(s)
            if let same = out.firstIndex(where: { abs($0.at.x - p.x) < 1 && abs($0.at.y - p.y) < 1 }) { out[same].part += part } else {
                out.append((i == layers.count - 1 ? "" : "~\(layers.count - 1 - i)", s, p, part))
            }
        }
        return out
    }

    /// How far left yours comes between two heights, in the window's measure.
    static func reach(_ items: [Item], _ id: String, _ top: Double, _ bottom: Double) -> Double {
        var left = Double.infinity
        for case .shape(let shape) in items where shape.id.hasPrefix(id) && shape.opacity > 0 {
            let at = shape.transform, half = (shape.stroke?.width ?? 0) / 2 * (at.a * at.a + at.b * at.b).squareRoot()
            var last = Point(0, 0)
            func see(_ p: Point) { if p.y > top - half, p.y < bottom + half { left = min(left, p.x - half) } }
            for step in shape.path.steps {
                switch step {
                case .move(let p): last = at(p)
                case .line(let p):
                    let end = at(p)
                    for i in 0...8 { let u = Double(i) / 8; see(Point(last.x + (end.x - last.x) * u, last.y + (end.y - last.y) * u)) }
                    last = end
                case .curve(let a, let b, let p):
                    let (a, b, end) = (at(a), at(b), at(p))
                    for i in 0...6 {
                        let u = Double(i) / 6, v = 1 - u
                        func mix(_ of: (Point) -> Double) -> Double { v * v * v * of(last) + 3 * v * v * u * of(a) + 3 * v * u * u * of(b) + u * u * u * of(end) }
                        see(Point(mix { $0.x }, mix { $0.y }))
                    }
                    last = end
                case .close: break
                }
            }
        }
        return left
    }
}
