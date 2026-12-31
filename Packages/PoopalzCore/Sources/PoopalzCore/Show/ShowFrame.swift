#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
import Android
#elseif canImport(Glibc)
import Glibc
#endif

extension Show {
    static func fade(_ u: Double) -> Double { exp(-u) }
    /// Rung like a jelly, and dying away.
    static func wobble(_ u: Double, _ rate: Double) -> Double { exp(-4.5 * u) * sin(rate * u) }
    static func springs(_ u: Double) -> Double { exp(-4 * u) * cos(19 * u) }
    static func breath(_ t: Double, _ own: Double, _ seed: Int) -> Double { sin(t * (1.9 + own * 0.3) + Double(seed % 1000)) }

    /// One moment of the show. Everything is in the window's own measure: 100 from the middle to its edge, 127 to its tip,
    /// with y going down. Clip it to ``window``, fill that with `background`, and draw the items in order.
    public struct Frame: Sendable, Equatable {
        public var background: Color
        public var items: [Item]
    }

    /// His teardrop, tip up.
    public static let window = Path(Art.window)
    /// From where they stand to the window.
    static let stage = Transform.move(0, -14) * .scale(0.94, 0.94)

    /// From the window's measure to the one touches are told in.
    public static func inside(_ x: Double, _ y: Double) -> Point { Point(x / 0.94, (y + 14) / 0.94) }

    /// The colour each kind wore in Ari's 2019 file. Three he hadn't drawn yet are mixed from them.
    public static func color(of kind: PooType) -> Color {
        switch kind {
        case .gassy: Color(0x889F2A)
        case .baby: Color(0x3C7AC1)
        case .brick: Color(0x96303C)
        case .perfect: Color(0x4EAC63)
        case .watery: Color(0x4E95B7)
        case .coffee: Color(0x51554D)
        case .beer: Color(0x9C9B00)
        case .stanky: Color(0x629D1C)
        case .giant: Color(0x6B8166)
        case .splash: Color(0x2F629C)
        case .spicy: Color(0xAA1427)
        case .explosive: Color(0xF89836)
        case .goodOl, .pizza, .warning: Color(0x61AFAE)
        }
    }

    private static let shine = Item.shape(Shape(id: "shine", path: .everywhere, fill: .radial([.init(at: 0, color: Color(0xFFFFFF, 0.34)), .init(at: 1, color: Color(0xFFFFFF, 0))], center: Point(0, -45), radius: 225)))
    private static let floor = Path.arc(0, 104, 130, 46)
    private static let card = Path("M-46 -28L46 -28L46 16L-46 16Z"), paper = Path(Art.paper)

    /// What he's saying, and a number that goes up each time he says something.
    public func said(at t: Double) -> (text: String, since: Double)? { t >= speech.at && !speech.text.isEmpty ? (speech.text, speech.at) : nil }

    /// Moved in just enough that something this wide isn't cut by the edge.
    private static func fit(_ x: Double, _ y: Double, _ half: Double) -> Point {
        let y = clamp(y, -72, 90), high = abs(y - 15) + 9, room = max(0, max(0, 104 * 104 - high * high).squareRoot() - half)
        return Point(clamp(x, -room, room), y)
    }

    /// `points` is how many each of its hundred gets, so that who's visiting and since when stay big enough to read.
    public func frame(at t: Double, isNight: Bool = false, points: Double = 1) -> Frame {
        let stage = Self.stage, things = props.map { ($0.kind, now($0.there, t)) }.filter { $0.1 > 0 }
        var items = [Self.shine]
        // He's too big to be standing on anything.
        let ground = 1 - there(.giant, t)
        if ground > 0 { items.append(.shape(Shape(id: "floor", path: Self.floor, fill: .flat(Color(0)), opacity: 0.1 * ground))) }
        func put(_ id: String, _ kind: PooType, _ q: Double, _ pieces: [Piece]?, _ at: Transform) {
            guard let pieces else { return }
            for (i, piece) in pieces.enumerated() {
                let way = isStill ? (at: Transform(), seen: q) : Self.arrives(kind, q, i, of: pieces.count)
                if way.seen > 0 { items.append(piece.item("\(id).\(kind)\(i)", in: at * way.at, at: t, still: isStill, opacity: way.seen)) }
            }
        }
        for (kind, q) in things { put("behind", kind, q, Art.behind[kind], stage) }
        let sign = signs, shown = Self.ease((t - sign.at) * 6), signed = sign.on ? shown : 1 - shown
        if signed > 0 {
            let at = stage * .move(guest == nil ? 0 : 36, 0)
            items.append(.shape(Shape(id: "sign", path: Self.card, fill: .flat(Color(0xFCF5EB)), stroke: Stroke(color: Color(0xFCF5EB), width: 8), transform: at, opacity: signed)))
            items.append(.text(Text(id: "sign.words", text: "BACK IN 5", size: 16, color: Color(0x71421D), transform: at * .move(0, -6), opacity: signed)))
        }
        // Yours stands in front, unless he's enormous, and then for as long as any of that is to be seen.
        let mine = figures(me, t), others = [guest, friend].compactMap { $0 }.flatMap { figures($0, t) }
        for f in mine.filter({ $0.h > 150 }) + others + mine.filter({ $0.h <= 150 }) {
            items += Self.draw(f, wearing: f.who == .me ? outfit : .bare, asleep: f.who == .me && sleepiness(t) > 0.5, at: t, still: isStill, in: stage)
        }
        for (kind, q) in things {
            if let held = Art.held[kind] {
                for f in mine {
                    let hand = Self.handTip(f.pose, right: true)
                    put("held" + f.layer, kind, q * f.opacity, held, stage * .move(f.x + (hand.x - Self.feet.x) * f.sx, f.y + (hand.y - Self.feet.y) * f.sy))
                }
            }
            put("front", kind, q, Art.inFront[kind], stage)
        }
        let dark = max(isNight ? 0.18 : 0, sleepiness(t) * 0.5)
        if dark > 0 { items.append(.shape(Shape(id: "dark", path: .everywhere, fill: .flat(Color(0x0B1030)), opacity: dark))) }
        fly(t, &items)
        words(t, &items, points)
        return Frame(background: backdrop(t), items: items)
    }

    private func fly(_ t: Double, _ items: inout [Item]) {
        for burst in flying where t >= burst.at && t < burst.at + 1.4 {
            for i in 0..<burst.count {
                func r(_ j: Int) -> Double { Self.hash(i * 7 + j, burst.seed) }
                let since = t - burst.at, life = 0.7 + r(4) * 0.6
                guard since <= life else { continue }
                // Still, they hang where they would have been.
                let u = isStill ? 0.3 : since, angle = r(0) * 6.283
                let at = Transform.move(burst.x + cos(angle) * (60 + r(1) * 110) * burst.speed * u, burst.y + (sin(angle) * 120 * burst.speed - 90) * u + 165 * u * u) * .turn(r(2) * 360 + (r(3) * 500 - 250) * u)
                let id = "bit\(burst.seed).\(i)", seen = Self.clamp((life - since) * 3, 0, 1)
                if burst.bit == .paper {
                    items.append(.shape(Shape(id: id, path: Self.paper, fill: .flat(Color([0xFCF5EB, 0xF2C53D, 0x61AFAE, 0xF89836][i % 4])), transform: at, opacity: seen)))
                } else {
                    for piece in Art.bits[burst.bit] ?? [] { items.append(piece.item(id, in: at, at: t, still: true, opacity: seen)) }
                }
            }
        }
    }

    /// What's yours, and the noises they make.
    private func words(_ t: Double, _ items: inout [Item], _ points: Double) {
        func text(_ id: String, _ words: String, _ size: Double, _ outline: Stroke, _ at: Point, _ opacity: Double) {
            if opacity > 0 { items.append(.text(Text(id: id, text: words, size: size * 0.94, color: Color(0xFFFFFF), outline: outline, transform: Self.stage * .move(at.x, at.y), opacity: opacity))) }
        }
        if let g = guest { label(g, t, &items, points) }
        if guest == nil, let friend {
            let big = Self.big(points), grown = big / 13
            // It's one line, so on a small wheel it goes above his eyes.
            let high = -72 + (big - 13) * 1.6, seen = isBusy(friend) ? 0 : hush(friend, t) * Self.clamp((t - friend.came - 0.1) * 4, 0, 1)
            for one in places(friend, t, { Self.fit($0.x - 6, grown > 1.2 ? high : max($0.y - $0.h * 1.16 - 12 * grown, high), 52 * grown) }, { _ in seen }) {
                text("tag" + one.layer, "Your new " + friend.kind.emoji, big, Self.outline, one.at, one.seen)
            }
        }
        for (i, sound) in heardNow.enumerated() where t >= sound.at && t < sound.at + 1 && !heardNow[(i + 1)...].contains(where: { $0.who == sound.who }) {
            guard let a = one(sound.who) else { continue }
            let u = t - sound.at
            // If his name is up, it goes first, from the same place.
            if hush(a, t) > 0, a.who == .guest ? tagged(t) > 0 : a.who == .friend && !isBusy(a) { continue }
            for one in places(a, t, { Self.fit($0.x + (a.who == .me ? 26 : 6), $0.y - $0.h * 1.05 - (isStill ? 6 : u * 16), Double(sound.text.count) * 4.6 + 4) }, { _ in Self.clamp((1 - u) * 3, 0, 1) }) {
                text("noise.\(sound.who.rawValue)" + one.layer, sound.text, 16, Stroke(color: Color(0x441400), width: 4), one.at, one.seen)
            }
        }
    }

    /// What VoiceOver says is going on.
    public var spoken: String {
        func whose(_ guest: Actor) -> String { "\(guest.name)’s \(guest.kind.hashtag)" + (guest.when.isEmpty ? "" : ", from \(guest.when)") }
        switch phase {
        case .out: return guest.map { "Your poo has popped out. In charge: \(whose($0))." } ?? "Your poo has popped out. Back in five."
        case .asleep: return "Your poo is asleep."
        default: return guest.map { "Your poo, with \(whose($0))." } ?? "Your poo."
        }
    }
}
