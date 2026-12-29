import Testing
@testable import PoopalzCore

/// The show, played without drawing it.
struct ShowTests {
    static let kinds = PooType.allCases.filter { $0 != .pizza && $0 != .warning }

    /// A pretend person who can't leave it alone.
    private struct Hand {
        var state: Int
        mutating func next() -> Double {
            state = state * 16807 % 2_147_483_647
            return Double(state) / 2_147_483_647
        }
    }

    private func numbers(_ transform: Show.Transform) -> [Double] { [transform.a, transform.b, transform.c, transform.d, transform.tx, transform.ty] }

    private func check(_ show: Show, at t: Double) {
        var ids: Set<String> = []
        for item in show.frame(at: t).items {
            let (id, transform, opacity) = switch item {
            case .shape(let shape): (shape.id, shape.transform, shape.opacity)
            case .text(let text): (text.id, text.transform, text.opacity)
            }
            let isNew = ids.insert(id).inserted, areFinite = (numbers(transform) + [opacity]).allSatisfy { $0.isFinite }
            #expect(isNew, "two of \(id) at \(t)")
            #expect(areFinite, "\(id) at \(t)")
            #expect((0...1).contains(opacity), "\(id) at \(t)")
        }
    }

    /// Five minutes of anything, then left alone for five more.
    @discardableResult private func play(_ seed: Int, still: Bool, checking: Bool = false) -> [String] {
        var show = Show(seed: seed, isStill: still, outfit: Show.outfit(on: seed)), hand = Hand(state: seed), t = 0.0, said: [String] = [], stops = 0.0, writes = 0.0
        show.enter(at: 0, saying: "Hello")
        func kind(_ u: Double) -> PooType { Self.kinds[Int(u * Double(Self.kinds.count))] }
        for i in 0..<9000 {
            t += 1.0 / 30
            switch hand.next() {
            case ..<0.004: show.visit(at: t, [.init(name: "Maya", kind: kind(hand.next()), when: "10 min ago")])
            case ..<0.02: show.poke(at: t, hand.next() * 160 - 80, hand.next() * 160 - 80)
            case ..<0.022: show.send(at: t, saying: "Gone.", toNobody: hand.next() < 0.3, waits: hand.next() < 0.3)
            case ..<0.024: show.warn(at: t)
            case ..<0.026: show.write(at: t, true); writes = t + 1
            case ..<0.028: show.grab(at: t, -56, 30); show.pull(at: t, 30, -30); show.letGo(at: t)
            case ..<0.031: stops = t + hand.next() * 2
            case ..<0.035: show.again(at: t)
            case ..<0.04: show.finger(at: t, hand.next() * 200 - 100, hand.next() * 200 - 100)
            default: break
            }
            if writes > 0, t > writes { show.write(at: t, false); writes = 0 }
            if stops > 0 {
                show.turn(at: t, to: t > stops ? show.kind : kind(hand.next()), speed: t > stops ? 0 : hand.next() * 1200, clockwise: true, by: 9)
                if t > stops { show.land(at: t); stops = 0 }
            }
            show.tick(at: t)
            if let now = show.said(at: t)?.text, now != said.last { said.append(now) }
            let me = show.me.doing
            if show.phase == .on, me.act != .walk, t - me.at > 0.7 { #expect(abs(show.stance(show.me, t).x) < 120, "left off stage, seed \(seed) at \(t)") }
            if checking, i % 3 == 0 { check(show, at: t) }
        }
        if show.phase == .send { show.again(at: t) }
        show.write(at: t, false)
        show.turn(at: t, to: show.kind, speed: 0, clockwise: true)
        let end = t + 300
        // Woken only when it asks to be.
        while show.nextChange < end { show.tick(at: show.nextChange) }
        #expect(show.phase == .asleep && show.guest == nil && show.friend == nil, "seed \(seed) ended \(show.phase), \(show.cues)")
        #expect(show.isFastAsleep(at: end))
        return said
    }

    @Test(arguments: 1...24) func aShowReplaysFromItsSeedAndNobodyIsLeftStanding(seed: Int) {
        let first = play(seed, still: seed % 4 == 0, checking: seed <= 8)
        #expect(first.count > 30)
        #expect(first == play(seed, still: seed % 4 == 0))
    }

    @Test(arguments: kinds) func everyKindKeepsCompanyWithEveryOther(guest: PooType) {
        for kind in Self.kinds {
            var show = Show(seed: 3)
            show.enter(at: 0, saying: "Hi")
            show.turn(at: 2, to: kind, speed: 0, clockwise: true)
            show.land(at: 2)
            show.visit(at: 3, [.init(name: "Jo", kind: guest, when: "an hour ago")])
            for i in 30..<200 { show.tick(at: Double(i) / 10); if i % 5 == 0 { check(show, at: Double(i) / 10) } }
            #expect(show.guest?.kind == guest)
        }
    }

    @Test(arguments: kinds) func everyKindHasPlentyToSay(kind: PooType) {
        #expect((Show.Lines.land[kind]?.count ?? 0) > 1)
        #expect((Show.Lines.gossip[kind]?.count ?? 0) > 1)
    }

    @Test func nothingIsSaidTwiceUntilAllOfItHasBeen() {
        var show = Show(seed: 5), lines = Show.Lines.poke, heard: [String] = []
        for _ in lines { heard.append(show.pick("test", lines)) }
        #expect(Set(heard) == Set(lines))
        // What he remembers comes back another day.
        lines = ["a", "b"]
        let one = show.pick("days", lines)
        var tomorrow = Show(seed: 9, memory: show.memory)
        #expect(tomorrow.pick("days", lines) != one)
    }

    @Test func heWearsAllTenBeforeAnyComesRoundAgain() {
        for round in 2070..<2090 {
            let days = (round * 10..<round * 10 + 11).map(Show.outfit)
            #expect(Set(days.prefix(10)).count == 10)
            #expect(days[9] != days[10])
        }
    }

    @Test func whoeverIsPokedAnswersAndTheOtherLooks() throws {
        var show = Show(seed: 2)
        show.enter(at: 0, saying: "Hi")
        show.visit(at: 3, [.init(name: "Jo", kind: .goodOl, when: "now")])
        for i in 30..<90 { show.tick(at: Double(i) / 10) }
        let guest = try #require(show.guest), at = show.stance(guest, 9)
        show.poke(at: 9, at.x, at.y - at.h / 2)
        #expect(show.guest?.doing.act == .poke)
        #expect(show.heardNow.last?.who == .guest)
        #expect(show.me.looking?.to == .other)
    }

    /// No signal, no party: it goes down with him to wait.
    @Test func aSendThatIsWaitingGetsNoHighFive() {
        for waits in [false, true] {
            var show = Show(seed: 2), acts: [Show.Act] = []
            show.enter(at: 0, saying: "Hi")
            show.send(at: 3, saying: "Line", waits: waits)
            for i in 90..<200 { show.tick(at: Double(i) / 30); if acts.last != show.me.doing.act { acts.append(show.me.doing.act) } }
            #expect(acts.contains(.slap) == !waits)
            #expect(acts.last == .jump)
            show.again(at: 8)
            #expect(show.me.doing.act == .climb && show.phase == .on)
        }
    }

    /// Reduce Motion: they change face and pose, and stay where they are.
    @Test func nobodyTravelsWhenStill() {
        var show = Show(seed: 4, isStill: true)
        show.enter(at: 0, saying: "Hi")
        for i in 30..<600 {
            let t = Double(i) / 30
            if i == 200 { show.poke(at: t, 0, 0) }
            show.tick(at: t)
            let a = show.stance(show.me, t), b = show.stance(show.me, t + 0.03)
            #expect(a.x == b.x && a.y == b.y && a.pose.hop == b.pose.hop, "at \(t)")
        }
    }
}
