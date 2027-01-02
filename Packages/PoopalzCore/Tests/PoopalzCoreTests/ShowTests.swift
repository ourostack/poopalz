import Foundation
import Testing
@testable import PoopalzRules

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
        var show = Show(seed: seed, isStill: still, outfit: Show.Outfit.allCases[abs(seed % Show.Outfit.allCases.count)]), hand = Hand(state: seed), t = 0.0, said: [String] = [], stops = 0.0, writes = 0.0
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

    /// Something else on each time, all of it before any comes round again, and he picks up where he left off after a restart.
    @Test func heWearsThemAllBeforeAnyComesRoundAgain() {
        var show = Show(seed: 5), worn: [Show.Outfit] = []
        for i in 0..<Show.Outfit.allCases.count * 3 {
            if i % 4 == 3 { show = Show(seed: i, memory: show.memory) }
            show.change()
            worn.append(show.outfit)
        }
        #expect(Set(worn.prefix(Show.Outfit.allCases.count)) == Set(Show.Outfit.allCases))
        #expect(zip(worn, worn.dropFirst()).allSatisfy { $0 != $1 })
        for outfit in Show.Outfit.allCases { #expect(Show.Lines.outfits[outfit] != nil, "\(outfit)") }
    }

    /// He's changed when he comes back up from the loo, and when he's been off, and never while he can be seen.
    @Test func heOnlyChangesOutOfSight() {
        var show = Show(seed: 1), last = Show.Outfit.bare, changes = 0
        show.enter(at: 0, saying: "Hi")
        for i in 30..<3000 {
            let t = Double(i) / 30
            if i == 100 { show.send(at: t, saying: "Gone.") }
            if i == 300 { show.again(at: t) }
            if i > 500, i < 600, i % 8 == 0 { show.poke(at: t, 0, 30) }
            let before = show.stance(show.me, t)
            show.tick(at: t)
            guard show.outfit != last else { continue }
            (last, changes) = (show.outfit, changes + 1)
            #expect(i == 300 || abs(before.x) > 150, "changed at \(before.x)")
        }
        #expect(changes == 2)
    }

    /// The answer came while the phone was away, so he never got to jump.
    @Test func heHasChangedAfterTheLooEvenIfHeNeverJumped() {
        var show = Show(seed: 1)
        show.open(at: 0, .init(name: "Ari", hour: 9, day: 3))
        let was = show.outfit
        show.send(at: 5, saying: "Gone.", isSure: false)
        show.tick(at: 5.2)
        show.again(at: 5.3)
        #expect(show.outfit != was)
    }

    /// Behind BACK IN 5 he changes once, however long you're away meanwhile.
    @Test func anOutfitNobodySawIsNotSpent() {
        var show = Show(seed: 1)
        show.open(at: 0, .init(name: "Ari", hour: 9, day: 3))
        for i in 0..<10 { show.tick(at: 5 + Double(i) / 5); show.poke(at: 5 + Double(i) / 5, 0, 30) }
        for i in 0..<20 where show.phase != .out { show.tick(at: 7 + Double(i) / 10) }
        #expect(show.phase == .out)
        let was = show.outfit
        show.changeWhileAway(at: 9)
        #expect(show.outfit == was)
        // He has something else on and is on his way, but nobody can see him yet.
        var t = 9.0
        while show.outfit == was, t < 17 { t += 0.05; show.tick(at: t) }
        let next = show.outfit
        #expect(next != was && show.phase == .out)
        show.changeWhileAway(at: t)
        #expect(show.outfit == next)
        // From when a cape's edge could be in view, you've seen that one.
        for later in [0.4, 1.1] {
            var back = show
            back.tick(at: t + later)
            #expect(back.phase == .out)
            back.changeWhileAway(at: t + later)
            #expect(back.outfit != next, "\(later) s in")
        }
    }

    @Test func heTalksAboutItOnceADay() {
        var show = Show(seed: 1)
        #expect(show.tells(on: 5) && !show.tells(on: 5) && show.tells(on: 6))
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

    // MARK: Things that went wrong once

    private func run(_ show: inout Show, to end: Double) { while show.nextChange <= end { show.tick(at: show.nextChange) } }
    private func pal(_ name: String) -> Show.Visitor { .init(name: name, kind: .goodOl, when: "an hour ago") }

    @Test func noTimeSeedOrDayCrashesIt() {
        for seed in [Int.min, -1, .max] {
            var show = Show(seed: seed, outfit: Show.Outfit.allCases[abs(seed % Show.Outfit.allCases.count)])
            show.enter(at: 0, saying: "Hi")
            show.visit(at: 1, [pal("Jo")])
            for t in [Double.nan, .infinity, -.infinity, 1e20, -5] {
                _ = show.frame(at: t)
                show.finger(at: t, 0, 0)
            }
            #expect(show.pick("none", []).isEmpty)
        }
    }

    /// He naps if nobody touches him, but not before everybody has been.
    @Test func everybodyExpectedComes() {
        for seed in 0..<60 {
            var show = Show(seed: seed), came: Set<String> = []
            show.enter(at: 0, saying: "Hi")
            show.expect([pal("Sam"), pal("Jo")], at: 3)
            for i in 0..<400 {
                show.tick(at: Double(i))
                if let guest = show.guest { came.insert(guest.name) }
                if show.phase == .asleep { show.touch(at: Double(i)) }
            }
            #expect(came == ["Sam", "Jo"], "seed \(seed)")
        }
    }

    @Test func sendingOnlyPutsOffWhoeverIsNext() {
        var show = Show(seed: 1)
        show.enter(at: 0, saying: "Hi")
        show.expect([pal("Sam"), pal("Jo")], at: 3)
        run(&show, to: 8)
        #expect(show.guest?.name == "Sam")
        show.send(at: 8, saying: "Gone.")
        run(&show, to: 15)
        show.again(at: 15)
        run(&show, to: 25)
        #expect(show.guest?.name == "Jo")
    }

    @Test func nobodyIsSwappedForSomebodyElse() {
        var show = Show(seed: 1)
        show.enter(at: 0, saying: "Hi")
        show.expect([pal("Sam")], at: 3)
        run(&show, to: 8)
        show.expect([pal("Jo")], at: 9)
        run(&show, to: 14)
        #expect(show.guest?.name == "Sam")
    }

    @Test func aNewOneStaysForItsHighFive() {
        var show = Show(seed: 1)
        show.enter(at: 0, saying: "Hi")
        show.send(at: 3, saying: "Gone.")
        run(&show, to: 4)
        show.again(at: 4)
        show.send(at: 4.2, saying: "Gone.")
        run(&show, to: 5.2)
        #expect(show.friend != nil)
    }

    @Test func pokedWhileYouWriteHeReadsOn() {
        var show = Show(seed: 1)
        show.enter(at: 0, saying: "Hi")
        show.write(at: 3, true)
        show.poke(at: 4, 0, 40)
        run(&show, to: 8)
        #expect(show.me.doing.act == .write)
    }

    /// Whatever he says, and whoever is there, his mouth only changes when his face does.
    @Test(arguments: 1...6) func hisMouthStaysStillWhileHeTalks(seed: Int) {
        var show = Show(seed: seed), mouths: [Show.Face: Double] = [:], lines = 0
        show.enter(at: 0, saying: "This is a line that takes him a good while to say.")
        for i in 0..<900 {
            let t = Double(i) / 15
            if i == 90 { show.expect([pal("Sam")], at: t) }
            if i % 200 == 150 { show.poke(at: t, 40, 0) }
            show.tick(at: t)
            if show.said(at: t) != nil { lines += 1 }
            func size(_ part: String) -> Double? {
                for case .shape(let shape) in show.frame(at: t).items where shape.id == part { return abs(shape.transform.a * shape.transform.d - shape.transform.b * shape.transform.c) }
                return nil
            }
            guard let mouth = size("me.mouth"), let body = size("me.body") else { continue }
            let face = show.figure(show.me, t).face, now = (mouth / body * 1000).rounded()
            #expect(mouths[face, default: now] == now, "\(face) at \(t), saying \(show.said(at: t)?.text ?? "nothing")")
            mouths[face] = now
        }
        #expect(lines > 100 && mouths.count > 1)
    }

    /// Sleeping before a line that's about to be said would say it late.
    @Test func aLineOnItsWayKeepsHimAwake() {
        var show = Show(seed: 1)
        show.enter(at: 0, saying: "Hi")
        run(&show, to: 20)
        show.say(at: 25, "Later")
        #expect(!show.isQuiet(at: 24.9))
    }

    @Test func newsDoesNotKeepAPhoneAwake() {
        var show = Show(seed: 1)
        show.enter(at: 0, saying: "Zzz…", asleep: true)
        show.expect([pal("Sam")], at: 3)
        run(&show, to: 20)
        #expect(show.isFastAsleep(at: 20))
        show.touch(at: 21)
        run(&show, to: 30)
        #expect(show.guest?.name == "Sam")
    }

    /// Never as if they were here now.
    @Test func spokenItSaysWhenTheyWent() {
        var show = Show(seed: 1)
        show.enter(at: 0, saying: "Hi")
        show.expect([pal("Sam")], at: 3)
        run(&show, to: 8)
        #expect(show.spoken == "Your poo, with Sam’s #good'ol, from an hour ago.")
        for i in 0..<10 { show.poke(at: 8 + Double(i) / 4, show.stance(show.me, 8).x, 40) }
        #expect(show.phase == .out)
        #expect(show.spoken.contains("an hour ago"))
    }

    @Test func heRemembersHavingBeenPoked() {
        var show = Show(seed: 1)
        show.enter(at: 0, saying: "Hi")
        let before = show.remembered
        show.poke(at: 3, 0, 0)
        #expect(show.memory.wasPoked && show.remembered > before)
    }

    /// The 🚨 can go while you're writing for something else.
    @Test func aWarningGetsHimBackFromWriting() {
        var show = Show(seed: 1)
        show.enter(at: 0, saying: "Hi")
        show.write(at: 3, true)
        show.warn(at: 4)
        run(&show, to: 200)
        #expect(show.isFastAsleep(at: 200))
    }

    /// He says it got there once it has, however long that takes, and the loo comes up as he jumps.
    @Test func heWaitsToHearHowItWent() {
        for (heard, ending) in [(0.2, Show.Ending.arrived), (9, .arrived), (9, .waits), (0.2, .onlyLogged)] {
            var show = Show(seed: 1)
            show.enter(at: 0, saying: "Hi")
            show.send(at: 3)
            for i in 0..<Int(heard * 10) {
                show.tick(at: 3 + Double(i) / 10)
                #expect(show.me.doing.act != .jump && !Show.Lines.sent.contains(show.said(at: 3 + Double(i) / 10)?.text ?? ""))
            }
            show.tick(at: 3 + heard)
            let comes = show.sent(at: 3 + heard, ending)
            #expect(comes < 2.3)
            run(&show, to: 3 + heard + comes)
            #expect(show.me.doing.act == .jump, "in the air after \(heard)")
            show.again(at: 20)
            run(&show, to: 200)
            #expect(show.isFastAsleep(at: 200))
        }
    }

    @Test func whoeverIsWaitingStillComesWhenAnotherHasBeen() {
        var show = Show(seed: 1), came: [String] = []
        show.enter(at: 0, saying: "Hi")
        show.expect([pal("Felix"), pal("Maya"), pal("Theo")], at: 3)
        for i in 0..<400 {
            show.tick(at: Double(i))
            if i == 20 { show.expect([pal("Dana"), pal("Theo")], at: 20) }
            if let name = show.guest?.name, name != came.last { came.append(name) }
            if show.phase == .asleep { show.touch(at: Double(i)) }
        }
        #expect(came == ["Felix", "Dana", "Theo", "Maya"])
    }

    @Test func howLongAgoKeepsUp() {
        var show = Show(seed: 1)
        show.enter(at: 0, saying: "Hi")
        show.expect([.init(name: "Sam", kind: .goodOl, when: "just now", at: 5)], at: 3)
        run(&show, to: 8)
        show.retell { ("\(Int($0)) minutes ago", "\(Int($0)) min") }
        #expect(show.spoken.contains("5 minutes ago"))
        #expect(show.frame(at: 8).items.contains { if case .text(let text) = $0 { text.text == "5 min" } else { false } })
    }

    /// Who's visiting and since when are big enough to read, on a wheel as small as a shut Duo's.
    @Test func theWordsStayReadable() {
        var show = Show(seed: 1)
        show.enter(at: 0, saying: "Hi")
        show.expect([.init(name: "Sam", kind: .goodOl, when: "an hour ago", brief: "1h ago")], at: 3)
        run(&show, to: 8)
        for points in [0.59, 0.67, 1.02] {
            let sizes = show.frame(at: 8, points: points).items.compactMap { if case .text(let text) = $0, text.id.hasPrefix("tag") { text.size * points } else { nil } }
            #expect(sizes.count == 2 && sizes.allSatisfy { $0 > 10.4 }, "\(sizes)")
        }
    }

    /// Over your poo's head, a pal's name would say yours is theirs.
    @Test(arguments: ["Jo", "Felix", "Bartholomew"]) func aNameIsOverWhoseItIs(name: String) {
        var show = Show(seed: 1)
        show.enter(at: 0, saying: "Hi")
        show.expect([.init(name: name, kind: .stanky, when: "20 minutes ago", brief: "20m ago")], at: 3)
        run(&show, to: 8)
        let mine = show.stance(show.me, 8).x, theirs = show.stance(show.guest!, 8).x
        for points in [0.59, 0.67, 0.77, 1.02] {
            for case .text(let tag) in show.frame(at: 8, points: points).items where tag.id.hasPrefix("tag") {
                #expect(abs(tag.transform.tx - theirs) < abs(tag.transform.tx - mine) / 2, "\(tag.text) at \(tag.transform.tx), on a wheel of \(points)")
            }
        }
    }

    // MARK: Curtain up

    @Test(arguments: 0..<20) func aHintIsAlwaysSaid(seed: Int) {
        for arrives in [0.2, 1.4, 2, 3.4, 5] {
            var show = Show(seed: seed), opening = Show.Opening(name: "Ari", hour: 9, day: seed), when: Double?
            opening.adds = "Lift the lid."
            show.open(at: 0, opening)
            for i in 0..<300 {
                let t = Double(i) / 10
                if i == Int(arrives * 10) { show.expect([pal("Sam")], at: t + 1) }
                if i == 32 { show.poke(at: t, 0, 20) }
                show.tick(at: t)
                if when == nil, show.said(at: t)?.text == "Lift the lid." { when = t }
                if when == nil { #expect(show.guest == nil) }
            }
            #expect((when ?? 99) < 12, "arrives \(arrives)")
            #expect(show.guest != nil)
        }
    }

    /// At night he's often asleep, which held it back until somebody woke him.
    @Test(arguments: 0..<24) func aHintIsSaidAtAnyHour(hour: Int) {
        var show = Show(seed: 1), opening = Show.Opening(name: "Ari", hour: hour, day: 3)
        opening.adds = "Lift the lid."
        show.open(at: 0, opening)
        let said = (0..<120).contains { i in
            show.tick(at: Double(i) / 10)
            return show.said(at: Double(i) / 10)?.text == "Lift the lid."
        }
        #expect(said)
    }

    /// He may nod off while he waits for an answer, and asks again when woken.
    @Test func aQuestionIsNotForgotten() {
        var show = Show(seed: 1), opening = Show.Opening(name: "Ari", hour: 9, day: 3)
        opening.asks = "Shall I?"
        show.open(at: 0, opening)
        run(&show, to: 200)
        #expect(show.isFastAsleep(at: 200))
        show.touch(at: 200)
        run(&show, to: 204)
        #expect(show.said(at: 204)?.text == "Shall I?")
        show.answer(at: 205, "Lovely.")
        #expect(show.said(at: 205)?.text == "Lovely." && !show.isWaiting)
        // Asked while he's still climbing out of the loo.
        show.send(at: 210)
        show.tick(at: 211)
        run(&show, to: 211 + show.sent(at: 211, .arrived))
        show.again(at: 215)
        show.ask(at: 215.1, "Shall I?")
        run(&show, to: 219)
        #expect(show.said(at: 219)?.text == "Shall I?")
    }

    @Test func whatMattersMostIsSaidFirst() {
        func first(_ change: (inout Show.Opening) -> Void) -> Show {
            var show = Show(seed: 1), opening = Show.Opening(name: "Ari", hour: 9, day: 3)
            change(&opening)
            show.open(at: 0, opening)
            run(&show, to: 2)
            return show
        }
        #expect(first { ($0.asks, $0.isOffline) = ("Shall I ping you?", true) }.said(at: 2)?.text == "Shall I ping you?")
        #expect(first { $0.isFirst = true }.said(at: 2)?.text.hasPrefix("Hi, Ari!") == true)
        #expect(first { $0.isOffline = true }.said(at: 2)?.text.hasPrefix("No signal.") == true)
        #expect(first { $0.hour = 3 }.phase == .asleep)
        #expect(first { ($0.hour, $0.visitors) = (3, [self.pal("Sam")]) }.phase == .on, "up for news")
        #expect(first { ($0.hour, $0.isFirst) = (3, true) }.phase == .on, "up to meet you")
    }

    @Test func itIsSpokenRightThrough() {
        for alone in [false, true] {
            var show = Show(seed: 1), opening = Show.Opening(name: "Ari", hour: 9, day: 3), said: [String] = []
            opening.isAlone = alone
            show.open(at: 0, opening)
            for i in 0..<120 { show.tick(at: Double(i) / 10); if let now = show.said(at: Double(i) / 10)?.text, now != said.last { said.append(now) } }
            #expect(said.count >= (alone ? 2 : 3))
            #expect(!alone || !said.contains(where: Show.Lines.quiet.contains))
        }
    }

    private func isColin(in show: Show, at t: Double) -> Bool {
        show.frame(at: t).items.contains { item in
            guard case .shape(let shape) = item else { return false }
            return shape.id.hasPrefix("colin")
        }
    }

    /// A hard fling that slows the way the wheel does, and when Colin was there to be seen.
    private func fling(_ show: inout Show, from start: Double) -> [Double] {
        var seen: [Double] = [], speed = 1800.0, t = start
        while speed > 20 {
            show.turn(at: t, to: .coffee, speed: speed, clockwise: true, by: speed / 30)
            show.tick(at: t)
            if isColin(in: show, at: t) {
                seen.append(t)
                #expect(show.said(at: t)?.text == Show.Lines.seesBrush)
            }
            (t, speed) = (t + 1.0 / 30, speed * pow(0.18, 1.0 / 30))
        }
        show.turn(at: t, to: .beer, speed: 0, clockwise: true)
        show.land(at: t)
        run(&show, to: t + 0.2)
        #expect(!isColin(in: show, at: t + 0.2))
        return seen
    }

    private func flung(_ seed: Int, still: Bool = false, memory: Show.Memory = .init()) -> Show {
        var show = Show(seed: seed, isStill: still, memory: memory)
        show.today = 7
        show.enter(at: 0, saying: "Hi")
        run(&show, to: 5)
        return show
    }

    @Test func aHardFlingMeetsColinAboutOneTimeInFive() {
        var met = 0
        for seed in 1...4000 {
            var show = flung(seed)
            show.turn(at: 5, to: .coffee, speed: 1800, clockwise: true)
            if show.colin(5.5) > 0 { met += 1 }
        }
        #expect((700...900).contains(met), "\(met) of 4000")
    }

    @Test func colinIsThereForAboutASecondWithTheShout() {
        var met = 0
        for seed in 1...60 {
            var show = flung(seed)
            let seen = fling(&show, from: 5)
            guard let first = seen.first, let last = seen.last else { continue }
            met += 1
            #expect((0.8...1.3).contains(last - first), "seed \(seed)")
        }
        #expect(met > 0)
    }

    @Test func colinNeverComesTwiceInADay() throws {
        for seed in 1...5 {
            var show = flung(seed), met = 0
            for i in 1...40 { met += fling(&show, from: Double(i) * 10).isEmpty ? 0 : 1 }
            #expect(met == 1, "seed \(seed)")
            // Shut and opened again the same day, and then the next day.
            let memory = try JSONDecoder().decode(Show.Memory.self, from: JSONEncoder().encode(show.memory))
            show = flung(seed + 100, memory: memory)
            for i in 1...40 { #expect(fling(&show, from: Double(i) * 10).isEmpty) }
            show.today = 8
            met = 0
            for i in 41...80 { met += fling(&show, from: Double(i) * 10).isEmpty ? 0 : 1 }
            #expect(met == 1, "seed \(seed), the next day")
        }
    }

    @Test func colinStaysAwayFromVisitorsAndWithReduceMotion() {
        for seed in 1...40 {
            var still = flung(seed, still: true)
            #expect(fling(&still, from: 5).isEmpty)
            var visited = flung(seed)
            visited.visit(at: 5, [pal("Sam")])
            run(&visited, to: 9)
            #expect(visited.guest != nil)
            #expect(fling(&visited, from: 9).isEmpty)
        }
    }

    @Test func aSpecialLineWaitsUntilHeCanSayIt() {
        var show = Show(seed: 1)
        show.enter(at: 0, saying: "Hi")
        show.special = "Special"
        show.turn(at: 5, to: .coffee, speed: 1500, clockwise: true)
        show.turn(at: 6, to: .beer, speed: 0, clockwise: true)
        show.land(at: 6.1)
        show.tick(at: 7)
        #expect(show.said(at: 7)?.text != "Special", "he's still dizzy")
        show.tick(at: 9)
        #expect(show.said(at: 9)?.text == "Special")
        show.tick(at: 11)
        #expect(show.special == nil)
    }

    @Test func aSpecialLineIsKeptWhenItIsCutShort() {
        var show = Show(seed: 1)
        show.enter(at: 0, saying: "Hi")
        show.special = "Special"
        show.turn(at: 5, to: .coffee, speed: 0, clockwise: true)
        show.land(at: 5)
        show.tick(at: 6)
        show.poke(at: 6, 0, 20)
        #expect(show.said(at: 6)?.text != "Special")
        run(&show, to: 10)
        #expect(show.special != nil)
        show.turn(at: 10, to: .beer, speed: 0, clockwise: true)
        show.land(at: 10)
        #expect(show.said(at: 10)?.text == "Special")
    }

    @Test func aSpecialLineIsNotSaidMidSpin() {
        var show = Show(seed: 1)
        show.enter(at: 0, saying: "Hi")
        show.special = "Special"
        show.turn(at: 5, to: .coffee, speed: 1500, clockwise: true)
        show.turn(at: 6, to: .beer, speed: 0, clockwise: true)
        show.land(at: 6.1)
        show.turn(at: 7.8, to: .coffee, speed: 1500, clockwise: true)
        show.tick(at: 9)
        #expect(show.said(at: 9)?.text != "Special")
        #expect(show.special != nil)
    }

    /// Whatever a visitor is in the middle of, from walking in to waving goodbye.
    @Test func nobodyTalksOverASpecialLine() {
        for tenths in stride(from: 30, to: 700, by: 3) {
            var show = Show(seed: tenths)
            show.enter(at: 0, saying: "Hi")
            show.expect([pal("Sam"), pal("Jo")], at: 3)
            let t = Double(tenths) / 10
            run(&show, to: t)
            guard show.phase == .on else { continue }
            show.special = "Special"
            show.turn(at: t, to: .coffee, speed: 0, clockwise: true)
            show.land(at: t)
            for i in 1..<29 {
                show.tick(at: t + Double(i) / 10)
                #expect(show.said(at: t + Double(i) / 10)?.text == "Special", "landed at \(t)")
            }
            #expect(show.special == nil)
            // Nobody's left standing about.
            run(&show, to: t + 150)
            #expect(show.guest == nil, "landed at \(t)")
        }
    }
}
