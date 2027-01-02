import Foundation
import Testing
@testable import PoopalzRules

/// Turned slowly, spun fast, stopped or turned back halfway, nothing on the little stage jumps from one frame to the next.
struct ShowMovesTests {
    /// What a drawing covers, near enough: where its corner points end up, and how much of it can be seen.
    private struct Seen { var points: [Show.Point], opacity: Double }

    private static func seen(_ frame: Show.Frame) -> [String: Seen] {
        var all: [String: Seen] = [:]
        for item in frame.items {
            switch item {
            // Faces are swapped behind a blink, and bits fly off.
            case .shape(let shape) where ![".eye", ".mouth", ".tongue", "bit", "shine", "dark"].contains(where: shape.id.contains):
                let points = shape.path.steps.compactMap { step -> Show.Point? in
                    switch step {
                    case .move(let p), .line(let p), .curve(_, _, let p): shape.transform(p)
                    case .close: nil
                    }
                }
                all[shape.id] = Seen(points: points, opacity: shape.opacity)
            case .text(let text) where !text.id.hasPrefix("noise") && !text.id.hasPrefix("bit"):
                all[text.id] = Seen(points: [text.transform(.init(0, 0)), text.transform(.init(text.size, 0))], opacity: text.opacity)
            default: break
            }
        }
        return all
    }

    /// What this is a part of, wherever he's standing.
    private static func part(_ id: String) -> String {
        guard let from = id.firstIndex(of: "~") else { return id }
        return String(id[..<from] + id[id.index(after: from)...].drop { $0.isNumber })
    }

    private static func channels(_ color: Show.Color) -> [Double] { [16, 8, 0].map { Double(color.hex >> $0 & 255) } }

    private struct Watcher {
        var last: Show.Frame? = nil, name: String, isStill: Bool, worst = 0.0
        mutating func look(_ show: Show, _ t: Double, names: Bool = true) {
            let frame = show.frame(at: t)
            defer { last = frame }
            guard let last else { return }
            let old = ShowMovesTests.seen(last).filter { names || !$0.key.hasPrefix("tag") }, new = ShowMovesTests.seen(frame).filter { names || !$0.key.hasPrefix("tag") }
            if isStill { places(old, new, t) } else { moves(old, new, t) }
            let shade = zip(ShowMovesTests.channels(last.background), ShowMovesTests.channels(frame.background)).map { abs($0 - $1) }.max()!
            #expect(shade < 20, "\(name): the colour jumped \(shade) at \(t)")
        }

        /// With Reduce Motion he can be in two places as one gives way to the other. What counts is how much of him there is at each.
        private mutating func places(_ old: [String: Seen], _ new: [String: Seen], _ t: Double) {
            func byPart(_ all: [String: Seen]) -> [String: [Seen]] { Dictionary(grouping: all) { ShowMovesTests.part($0.key) }.mapValues { $0.map(\.value) } }
            // The further off, the less it counts, so nothing is there one frame and not the next for having swayed a little.
            func at(_ place: [Show.Point], _ all: [Seen]) -> Double {
                all.reduce(0) { sum, one in
                    let far = zip(one.points, place).map { max(abs($0.x - $1.x), abs($0.y - $1.y)) }.max() ?? 0
                    return sum + one.opacity * min(max((50 - far) / 40, 0), 1)
                }
            }
            let (old, new) = (byPart(old), byPart(new))
            for id in Set(old.keys).union(new.keys) {
                let (a, b) = (old[id] ?? [], new[id] ?? [])
                for one in a + b {
                    let cut = abs(at(one.points, a) - at(one.points, b))
                    worst = max(worst, cut)
                    #expect(cut < 0.2, "\(name): \(id) cut by \(cut) at \(t)")
                }
            }
        }

        private mutating func moves(_ old: [String: Seen], _ new: [String: Seen], _ t: Double) {
            for id in Set(old.keys).union(new.keys) {
                let (a, b) = (old[id], new[id]), most = max(a?.opacity ?? 0, b?.opacity ?? 0), blink = abs((a?.opacity ?? 0) - (b?.opacity ?? 0))
                worst = max(worst, blink)
                #expect(blink < 0.2, "\(name): \(id) went from \(a?.opacity ?? 0) to \(b?.opacity ?? 0) at \(t)")
                guard most > 0.08, let a, let b, a.points.count == b.points.count else { continue }
                // A whole wave along looks the same.
                let wave = id.hasPrefix("front.splash") ? 56 * Show.stage.a : 0
                let far = zip(a.points, b.points).map { max(min(abs($0.x - $1.x), wave > 0 ? abs(abs($0.x - $1.x) - wave) : .infinity), abs($0.y - $1.y)) }.max() ?? 0
                worst = max(worst, far)
                #expect(far < 17, "\(name): \(id) jumped \(far) at \(t)")
            }
        }
    }

    enum Way: CaseIterable, Sendable { case slow, quick, back, stops }

    @Test(arguments: ShowTests.kinds, Way.allCases) func nothingJumpsOnTheWayToTheNext(kind: PooType, way: Way) {
        let kinds = ShowTests.kinds, first = kinds.firstIndex(of: kind)!
        for (isStill, isAlone) in [(false, true), (false, false), (true, true), (true, false)] {
            var show = Show(seed: 4, isStill: isStill), watcher = Watcher(name: "\(kind) \(way)\(isStill ? " still" : "")\(isAlone ? "" : " with Felix")", isStill: isStill)
            show.enter(at: 0, saying: "Hi")
            show.turn(at: 0.1, to: kind, speed: 0, clockwise: true)
            show.land(at: 2)
            if !isAlone { show.visit(at: 2.1, [.init(name: "Felix", kind: .goodOl, when: "a while ago", brief: "6m ago")]) }
            var at = first, lands = -1.0
            func step(_ by: Int) -> PooType { at = (at + by + kinds.count) % kinds.count; return kinds[at] }
            for i in 960..<1680 {
                let t = Double(i) / 120, n = i - 960
                show.tick(at: t)
                switch way {
                // A click every second, landing on each.
                case .slow:
                    if n % 120 == 0, n < 600 { show.turn(at: t, to: step(1), speed: 40, clockwise: true, by: 30) }
                    if n % 120 == 40, n < 600 { lands = t }
                case .quick:
                    if n % 6 == 0, n < 200 { show.turn(at: t, to: step(1), speed: 600, clockwise: true, by: 30) }
                    if n == 206 { show.turn(at: t, to: kinds[at], speed: 100, clockwise: true) }
                    if n == 220 { lands = t }
                // One on, and straight back, before he's got there.
                case .back:
                    if n % 180 == 0, n < 540 { show.turn(at: t, to: step(1), speed: 60, clockwise: true, by: 30) }
                    if n % 180 == 16, n < 540 { show.turn(at: t, to: step(-1), speed: 60, clockwise: false, by: 30) }
                    if n % 180 == 30, n < 540 { lands = t }
                case .stops:
                    if n % 90 == 0, n < 540 { show.turn(at: t, to: step(1), speed: 90, clockwise: true, by: 30) }
                    if n % 90 == 8, n < 540 { lands = t }
                }
                if lands == t {
                    show.turn(at: t, to: kinds[at], speed: 0, clockwise: true)
                    show.land(at: t)
                }
                watcher.look(show, t)
            }
            #expect(watcher.worst > 0.01)
        }
    }

    /// Sped up, turned back, slowed and stopped in the middle of a tumble, he goes on from the way up he was, and his legs keep going.
    @Test(arguments: [true, false]) func aTumbleIsNeverTurnedOverInOneGo(isAlone: Bool) {
        var show = Show(seed: 4), last: [Show.Who: Double] = [:], legs: [Double] = []
        show.enter(at: 0, saying: "Hi")
        if !isAlone { show.visit(at: 2, [.init(name: "Felix", kind: .goodOl, when: "a while ago")]) }
        for i in 960..<1800 {
            let t = Double(i) / 120, n = i - 960
            show.tick(at: t)
            switch n {
            case 0: show.turn(at: t, to: .goodOl, speed: 900, clockwise: true, by: 8)
            case 40: show.turn(at: t, to: .goodOl, speed: 900, clockwise: false, by: 8)
            case 41..<300: show.turn(at: t, to: .goodOl, speed: 900 - Double(n - 40) * 2.2, clockwise: false, by: 4)
            case 300: show.turn(at: t, to: .goodOl, speed: 1200, clockwise: true, by: 8)
            case 345:
                show.turn(at: t, to: .goodOl, speed: 0, clockwise: true)
                show.land(at: t)
            // Off again before he's upright.
            case 355: show.turn(at: t, to: .goodOl, speed: 1000, clockwise: false, by: 8)
            case 400..<600: show.turn(at: t, to: .goodOl, speed: 600 - Double(n - 400), clockwise: false, by: 4)
            case 600:
                show.turn(at: t, to: .goodOl, speed: 0, clockwise: true)
                show.land(at: t)
            default: break
            }
            for a in show.all {
                let spin = show.stance(a, t).spin
                if let was = last[a.who] { #expect(abs(Show.short(spin - was)) < 25, "\(a.who) turned \(Show.short(spin - was)) at \(n)") }
                last[a.who] = spin
            }
        }
        // Run, with the wheel slowing down all the while.
        for i in 1920..<2040 {
            let t = Double(i) / 120
            show.tick(at: t)
            show.turn(at: t, to: .goodOl, speed: 320 - Double(i - 1920), clockwise: true, by: 2)
            legs.append(show.stance(show.me, t).pose.legL)
        }
        #expect(legs.suffix(90).max()! - legs.suffix(90).min()! > 60)
    }

    /// He's each kind as your finger gets there, with his things, before you let go. Letting go doesn't start him again.
    @Test(arguments: ShowTests.kinds, [false, true]) func turnedSlowlyHeIsEachKindBeforeYouLetGo(kind: PooType, isStill: Bool) {
        var show = Show(seed: 4, isStill: isStill)
        show.enter(at: 0, saying: "Hi")
        show.tick(at: 5)
        show.turn(at: 5, to: kind == .goodOl ? .coffee : .goodOl, speed: 0, clockwise: true)
        show.land(at: 5)
        for i in 0...8 { show.turn(at: 8 + Double(i) / 10, to: kind, speed: 40, clockwise: true, by: 4) }
        let held = show.stance(show.me, 8.8), scene = Show.scene(kind)
        #expect(abs(held.h - scene.h) < 2 && abs(held.x - scene.x) < 3 && held.opacity > 0.99)
        #expect(show.there(kind, 8.8) > 0.99)
        show.turn(at: 8.8, to: kind, speed: 0, clockwise: true)
        show.land(at: 8.8)
        #expect(show.there(kind, 8.8) > 0.99 && abs(show.stance(show.me, 8.8).h - held.h) < 0.1)
    }

    /// With Reduce Motion he fades out and in once, however quickly the wheel stops after the turn.
    @Test(arguments: ShowTests.kinds, [0.05, 0.1, 0.2, 0.3, 0.6]) func theCalmWayFadesOnce(kind: PooType, after: Double) {
        for to in ShowTests.kinds where to != kind { for isPoked in [false, true] {
            var show = Show(seed: 4, isStill: true), goings = 0, last = 1.0, isGoing = false
            show.enter(at: 0, saying: "Hi")
            show.turn(at: 0.1, to: kind, speed: 0, clockwise: true)
            show.land(at: 2)
            // Turned while he's still laughing about it.
            if isPoked { show.tick(at: 8.4); show.poke(at: 8.4, 0, 30) }
            show.tick(at: 9)
            show.turn(at: 9, to: to, speed: 60, clockwise: true, by: 30)
            for i in 0..<120 {
                let t = 9 + Double(i) / 60
                if i == Int(after * 60) {
                    show.turn(at: t, to: to, speed: 0, clockwise: true)
                    show.land(at: t)
                }
                show.tick(at: t)
                let now = show.stance(show.me, t).opacity
                if now < last - 0.001, !isGoing { (goings, isGoing) = (goings + 1, true); #expect(t < 9.05, "\(kind) to \(to) went late") } else if now > last + 0.001 { isGoing = false }
                last = now
            }
            #expect(goings == 1 && last > 0.99, "\(kind) to \(to), poked \(isPoked)")
        } }
    }

    /// Spun fast and let go, he's dizzy, he laughs and he settles down, and with Reduce Motion he and his pal are there all the while.
    @Test(arguments: ShowTests.kinds, [true, false]) func theCalmWayNobodyBlinksOutOnceItStops(kind: PooType, isAlone: Bool) {
        let kinds = ShowTests.kinds, first = kinds.firstIndex(of: kind)!
        var show = Show(seed: 4, isStill: true), watcher = Watcher(name: "\(kind)\(isAlone ? "" : " with Felix")", isStill: true), acts: [Show.Act] = [], most = ["me": 0.0, "guest": 0]
        show.enter(at: 0, saying: "Hi")
        if !isAlone { show.visit(at: 2, [.init(name: "Felix", kind: .goodOl, when: "a while ago", brief: "6m ago")]) }
        for i in 960..<2400 {
            let t = Double(i) / 120, n = i - 960
            show.tick(at: t)
            if n % 6 == 0, n < 120 { show.turn(at: t, to: kinds[(first + 20 - n / 6) % kinds.count], speed: 900, clockwise: true, by: 30) }
            if n == 120 {
                show.turn(at: t, to: kind, speed: 0, clockwise: true)
                show.land(at: t)
            }
            if acts.last != show.me.doing.act { acts.append(show.me.doing.act) }
            watcher.look(show, t)
            let seen = Self.seen(show.frame(at: t))
            // Becoming the one it stopped on is the one time he's gone. From then on there's only ever more of him.
            for who in ["me", "guest"] where n > 170 && (who == "me" || !isAlone) {
                let there = seen.reduce(0) { $0 + (Self.part($1.key) == who + ".body" ? $1.value.opacity : 0) }
                #expect(there > (n > 200 ? 0.97 : most[who]! - 0.001), "\(who) was only \(there) there at \(t), with yours at \(show.me.doing.act)")
                most[who] = min(there, 0.97)
            }
            let isNamed = seen.contains { $0.key.hasPrefix("tag") && $0.value.opacity > 0 }
            #expect(!isNamed || !show.frame(at: t).items.contains { if case .text(let text) = $0 { text.id.hasPrefix("noise.guest") && text.opacity > 0 } else { false } }, "he shouts over his name at \(t)")
        }
        #expect(acts.contains(.dizzy) && acts.contains(.home) && (isAlone || acts.contains(.poke)))
    }

    /// Taps come while he's still changing how he stands. Nobody cuts, he's never in two places for long, and his pal is never hidden
    /// by an enormous one on his way out.
    @Test(arguments: ShowTests.kinds) func theCalmWayTakesAnyTap(kind: PooType) {
        var show = Show(seed: 4, isStill: true), watcher = Watcher(name: "\(kind) tapped", isStill: true), doubled = 0
        show.enter(at: 0, saying: "Hi")
        show.turn(at: 1, to: kind, speed: 0, clockwise: true)
        show.land(at: 1)
        show.visit(at: 2, [.init(name: "Bartholomew", kind: .goodOl, when: "a while ago", brief: "6m ago")])
        let taps: [Int: Double] = [720: 40, 744: -56, 834: -56, 1000: -56, 1012: 40, 1560: 40, 1584: 40, 1800: -56, 1812: -56]
        for i in 600..<2400 {
            let t = Double(i) / 120
            show.tick(at: t)
            if i == 1012 { #expect(show.who(at: t, -56, 40) == .guest, "he's still to be seen there") }
            if let x = taps[i] { show.poke(at: t, x, 40) }
            if i == 1300 { show.write(at: t, true) }
            if i == 1420 { show.write(at: t, false) }
            // From when he puts his pen down, his arm swings through the name, and that goes in a frame or two (#645).
            watcher.look(show, t, names: i < 1420)
            let mine = show.figures(show.me, t), ids = show.frame(at: t).items.map { if case .shape(let shape) = $0 { shape.id } else { "" } }
            let there = mine.reduce(0) { $0 + $1.opacity }
            #expect(there > 0.97 && there < 1.03, "only \(there) of him at \(t), at \(show.me.doing.act)")
            doubled = mine.count { $0.opacity > 0.1 } > 1 ? doubled + 1 : 0
            #expect(doubled < 72, "in two places for \(doubled) frames at \(t)")
            if let pal = ids.firstIndex(of: "guest.body") {
                for one in mine where one.h > 150 { #expect(ids.firstIndex(of: "me\(one.layer).body")! < pal, "he's over his pal at \(t)") }
            }
        }
    }

    /// Whatever comes while he's becoming another kind, he's back when he would have been, and in one place.
    @Test(arguments: ShowTests.kinds, [0.05, 0.1, 0.16, 0.25, 0.35]) func theCalmWayWaitsForNothingHalfGone(kind: PooType, after: Double) {
        for comes in [false, true] {
            var show = Show(seed: 4, isStill: true), away = 0, doubled = 0
            show.enter(at: 0, saying: "Hi")
            show.turn(at: 0.1, to: kind == .coffee ? .beer : .coffee, speed: 0, clockwise: true)
            show.land(at: 1)
            let pal = Show.Visitor(name: "Felix", kind: .goodOl, when: "a while ago", brief: "6m ago")
            if !comes { show.visit(at: 2, [pal]) }
            show.tick(at: 9)
            show.turn(at: 9, to: kind, speed: 40, clockwise: true, by: 30)
            for i in 0..<240 {
                let t = 9 + Double(i) / 120
                show.tick(at: t)
                if i == Int(after * 120) {
                    if comes {
                        show.visit(at: t, [pal])
                    } else {
                        let his = show.stance(show.guest!, t)
                        show.poke(at: t, his.x, his.y - his.h / 2)
                        #expect(show.guest!.pokes == 1, "the tap missed his visitor")
                    }
                }
                let mine = show.figures(show.me, t)
                if mine.reduce(0, { $0 + $1.opacity }) < 0.6 { away += 1 }
                doubled = mine.count { $0.opacity > 0.1 } > 1 ? doubled + 1 : 0
                #expect(doubled < 72, "\(kind) in two places for \(doubled) frames at \(t)")
            }
            #expect(away < 36, "\(kind) \(comes ? "visited" : "tapped") after \(after) was gone for \(away) frames")
        }
    }

    /// Tapped, and then spun while he's still shouting about it.
    @Test(arguments: [false, true], [0.7, 0.8, 0.9, 1.0]) func hisNameStaysAwayUntilTheLastNoise(isStill: Bool, after: Double) {
        var show = Show(seed: 4, isStill: isStill), last = 0.0
        show.enter(at: 0, saying: "Hi")
        show.visit(at: 2, [.init(name: "Felix", kind: .goodOl, when: "a while ago", brief: "6m ago")])
        for i in 720..<1080 {
            let t = Double(i) / 120
            show.tick(at: t)
            if i == 840 { show.poke(at: t, -56, 40) }
            if i == 840 + Int(after * 120) { show.turn(at: t, to: show.kind, speed: 900, clockwise: true, by: 30) }
            let hush = show.hush(show.guest!, t)
            #expect(i == 720 || abs(hush - last) < 0.2, "from \(last) to \(hush) at \(t)")
            last = hush
        }
    }

    /// The word is there the moment their hands meet, with no name up to wait for.
    @Test(arguments: [false, true]) func theSmackIsHeardAsTheyMeet(isStill: Bool) {
        var show = Show(seed: 4, isStill: isStill), smacks = false
        show.enter(at: 0, saying: "Hi")
        show.visit(at: 2, [.init(name: "Felix", kind: .goodOl, when: "a while ago", brief: "6m ago")])
        show.tick(at: 9)
        show.send(at: 9, saying: "Gone.")
        for i in 1080..<1320 {
            let t = Double(i) / 120
            show.tick(at: t)
            guard let sound = show.heardNow.first(where: { $0.text == "SMACK!" && t >= $0.at && t < $0.at + 0.5 }) else { continue }
            smacks = true
            #expect(show.frame(at: t).items.contains { if case .text(let text) = $0 { text.text == "SMACK!" && text.opacity > 0.9 } else { false } }, "nothing to see \(t - sound.at) in")
        }
        #expect(smacks)
    }

    /// A fast spin that stops soon leaves him dizzy, on another kind or not, and with Reduce Motion too.
    @Test(arguments: [false, true], [false, true]) func aFastSpinAlwaysEndsDizzy(isStill: Bool, isAnother: Bool) {
        for slows in [[0.0], [600, 0], [600, 60, 0]] {
            var show = Show(seed: 4, isStill: isStill), t = 5.0
            show.enter(at: 0, saying: "Hi")
            show.turn(at: 0.1, to: .coffee, speed: 0, clockwise: true)
            show.land(at: 2)
            show.tick(at: t)
            show.turn(at: t, to: .coffee, speed: 900, clockwise: true, by: 90)
            for speed in slows {
                t += 0.2
                show.tick(at: t)
                show.turn(at: t, to: isAnother && speed < 100 ? .beer : .coffee, speed: speed, clockwise: true, by: 10)
            }
            show.land(at: t)
            #expect(show.me.doing.act == .dizzy, "\(slows)")
            t += 4
            show.tick(at: t)
            #expect(show.me.doing.act == .home && show.there(isAnother ? .beer : .coffee, t) > 0.99, "\(slows)")
        }
    }

    /// Flings the wheel and lets it run down by itself, as both wheels do, past each kind on the way. Gives back when it stopped.
    private static func fling(_ show: inout Show, at start: Double, _ speed: Double, poked: Double = 0) -> Double {
        let kinds = ShowTests.kinds, first = kinds.firstIndex(of: show.kind)!
        var t = start, speed = speed, turned = 0.0, isPoked = poked == 0
        while speed > 40 {
            t += 1.0 / 120
            turned += speed / 120
            show.tick(at: t)
            show.turn(at: t, to: kinds[(first + Int(turned / 30)) % kinds.count], speed: speed, clockwise: true, by: speed / 120)
            if !isPoked, speed < poked {
                isPoked = true
                show.poke(at: t, 0, 20)
            }
            speed *= pow(0.18, 1.0 / 120)
        }
        show.turn(at: t, to: show.kind, speed: 2, clockwise: true)
        show.tick(at: t + 0.4)
        show.turn(at: t + 0.4, to: show.kind, speed: 0, clockwise: true)
        show.land(at: t + 0.4)
        return t + 0.4
    }

    /// Only a fling that was fast leaves him dizzy when it runs down by itself, and he's on the kind it stopped on.
    @Test(arguments: [false, true], [300.0, 800, 900, 1400, 2400]) func aFastFlingThatRunsDownEndsDizzy(isStill: Bool, speed: Double) {
        var show = Show(seed: 4, isStill: isStill)
        show.enter(at: 0, saying: "Hi")
        let t = Self.fling(&show, at: 5, speed)
        #expect(show.me.doing.act == (speed > 820 ? .dizzy : .home))
        #expect(!isStill || show.me.doing.act == .home || show.me.doing.being == show.kind)
        show.tick(at: t + 4)
        #expect(show.me.doing.act == .home && show.there(show.kind, t + 4) > 0.99)
    }

    /// Flung again while he's dizzy, he's dizzy for as long as the first time.
    @Test func flungAgainHeIsDizzyForJustAsLong() {
        var show = Show(seed: 4)
        show.enter(at: 0, saying: "Hi")
        let t = Self.fling(&show, at: 5, 900)
        #expect(show.me.doing.act == .dizzy)
        let again = Self.fling(&show, at: t, 830)
        show.tick(at: again + 0.9)
        #expect(show.me.doing.act == .dizzy)
        show.tick(at: again + 2)
        #expect(show.me.doing.act == .home)
    }

    /// A poke while it runs down doesn't spare him, and doesn't make it shorter.
    @Test(arguments: [850.0, 500, 200]) func pokedOnTheWayHeStillEndsDizzy(poked: Double) {
        var show = Show(seed: 4)
        show.enter(at: 0, saying: "Hi")
        let t = Self.fling(&show, at: 5, 900, poked: poked)
        #expect(show.me.doing.act == .dizzy)
        show.tick(at: t + 0.9)
        #expect(show.me.doing.act == .dizzy)
    }

    /// A finger slowing it down is never quite steady. He stays dizzy, and it ends, also while the wheel still turns.
    @Test(arguments: [149.0, 151]) func anUnsteadyFingerLeavesHimDizzy(last: Double) {
        var show = Show(seed: 4)
        show.enter(at: 0, saying: "Hi")
        for (i, speed) in [900, 400, 149, 151, 149, last].enumerated() {
            show.tick(at: 5 + Double(i) / 10)
            show.turn(at: 5 + Double(i) / 10, to: .goodOl, speed: speed, clockwise: true, by: 10)
        }
        #expect(show.me.doing.act == .dizzy)
        show.tick(at: 8)
        #expect(show.me.doing.act == (last > 150 ? .run : .home))
    }

    /// Dropped or warned while he's dizzy, he does that to its end.
    @Test(arguments: [false, true]) func gettingOverItNeverCutsInOnWhatComesNext(isWarning: Bool) {
        var show = Show(seed: 4)
        show.enter(at: 0, saying: "Hi")
        show.tick(at: 5)
        show.turn(at: 5, to: .goodOl, speed: 900, clockwise: true, by: 10)
        show.turn(at: 5.2, to: .goodOl, speed: 0, clockwise: true)
        show.land(at: 5.2)
        show.tick(at: 6.7)
        #expect(show.me.doing.act == .dizzy)
        if isWarning { show.warn(at: 6.7) } else { show.send(at: 6.7, saying: "Gone.") }
        show.tick(at: 7.4)
        let act = show.me.doing.act
        show.tick(at: 7.6)
        #expect(act != .dizzy && act != .home && show.me.doing.act == act)
    }
}
