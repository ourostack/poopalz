import Foundation
import Testing
@testable import PoopalzCore
@testable import PoopalzRules

@Suite struct Playing {
    private func thing(_ id: String = "0a1b2c3d", n: Int = 1, by: Int = 0, x: Double = 0.5, y: Double = 0.5, vx: Double = 0, vy: Double = 0, held: Bool = false, age: Double = 0) -> PlayThing {
        PlayThing(id: id, kind: .goodOl, n: n, by: by, x: x, y: y, vx: vx, vy: vy, held: held, age: age)
    }

    @Test func twoPhonesShowTheSameWhateverTheirFrameRate() {
        var (fast, slow) = (PlayField(), PlayField())
        for id in ["00000000", "7fffffff", "12345678", "ffffffff"] {
            let flung = thing(id, x: 0.2, y: 0.8, vx: 3, vy: -4)
            fast.put(flung)
            slow.put(flung)
        }
        for frame in 1...120 { fast.advance(to: Double(frame) / 120) }
        for frame in 1...10 { slow.advance(to: Double(frame) / 10) }
        #expect(fast.spots == slow.spots)
        #expect(fast.isMoving)
    }

    @Test func everythingStaysOnTheScreenAndComesToRestInAHeap() {
        var field = PlayField()
        for _ in 0..<40 { field.put(thing(PlayThing.newID(), x: .random(in: 0...1), y: .random(in: 0...1), vx: .random(in: -6...6), vy: .random(in: -6...6))) }
        for frame in 1...720 {
            field.advance(to: Double(frame) / 60)
            #expect(field.spots.allSatisfy { (0.0...1).contains($0.x) && (0.0...1).contains($0.y) })
        }
        #expect(!field.isMoving)
        #expect(field.spots.allSatisfy { $0.y > 0.8 && $0.speed == 0 && $0.squash == 0 })
        #expect(Set(field.spots.map(\.y)).count > 20)
    }

    @Test func somebodyWhoComesInLateSeesWhatTheOthersSee() {
        var here = PlayField()
        here.advance(to: 100)
        here.put(thing(vx: 2, vy: -3))
        here.advance(to: 100.5)
        var late = PlayField()
        late.advance(to: 7)
        for one in here.all() { late.put(one) }
        late.advance(to: 7)
        let (a, b) = (here.spots[0], late.spots[0])
        #expect(abs(a.x - b.x) < 0.05 && abs(a.y - b.y) < 0.05)
        here.advance(to: 120)
        late.advance(to: 27)
        #expect(here.spots.map { [$0.x, $0.y, $0.turn, $0.speed] } == late.spots.map { [$0.x, $0.y, $0.turn, $0.speed] })
    }

    @Test func onlyWhatAFingerLetGoOfGoesInTheLooAndOnEveryPhone() {
        var (here, there) = (PlayField(), PlayField())
        // One rains into it, one is picked up and flung in off the wall, one is let go of right over it.
        here.put(thing("11111111", x: 0.5, y: 0.1))
        here.put(thing("22222222", x: 0.2, y: 0.9))
        here.put(here.touched("22222222", by: 1, at: 0.45, 0.5, vx: 0.02, vy: -2, held: false)!)
        here.put(thing("33333333", x: 0.2, y: 0.9))
        here.put(here.touched("33333333", by: 2, at: 0.5, 0.85, held: true)!)
        here.advance(to: 0.3)
        #expect(here.count == 3)
        here.put(here.touched("33333333", by: 2, at: 0.5, 0.85, held: false)!)
        for one in here.all() { there.put(one) }
        for frame in 1...300 { here.advance(to: 0.3 + Double(frame) / 60) }
        there.advance(to: 9)
        let news = here.news()
        #expect(Set(news.scored.map(\.id)) == ["22222222", "33333333"])
        #expect(Set(news.scored.map(\.by)) == [1, 2])
        #expect(here.spots.map(\.id) == ["11111111"])
        #expect(there.spots.map(\.id) == ["11111111"])
        #expect(!here.hasNews)
    }

    @Test func oneFlungAtTheTopSaysWhereItHit() {
        var field = PlayField()
        field.put(thing(x: 0.3, y: 0.5, vy: -4))
        field.advance(to: 0.5)
        #expect(!field.hasNews)
        field.put(field.touched("0a1b2c3d", by: 3, at: 0.3, 0.5, vy: -4, held: false)!)
        field.advance(to: 1)
        let hits = field.news().splats
        #expect(hits.count == 1 && hits[0].by == 3 && abs(hits[0].x - 0.3) < 0.01)
    }

    @Test func oneThatWentInStaysInWhateverOthersLastHeard() {
        var field = PlayField()
        let held = thing(n: 2, by: 3, x: 0.5, y: 0.85, held: true)
        field.put(held)
        field.put(field.touched("0a1b2c3d", by: 3, at: 0.5, 0.85, held: false)!)
        field.advance(to: 1)
        #expect(field.news().scored.count == 1)
        // The others missed it: what they still see held doesn't come back, and they're told.
        field.put(held)
        #expect(field.count == 0)
        #expect(field.all(by: 3).map(\.n) == [3])
        #expect(field.all().isEmpty)
        // Somebody who caught it since has it.
        field.put(thing(n: 4, by: 1, x: 0.5, y: 0.5, held: true))
        #expect(field.count == 1)
        field.flush(1)
        #expect(field.all(by: 3).isEmpty)
    }

    @Test func anOldThrowDoesntHitAFaceAgain() {
        var field = PlayField()
        var old = thing(x: 0.3, y: 0.5, vy: -4)
        (old.thrown, old.age) = (true, 60)
        field.advance(to: 100)
        field.put(old)
        field.advance(to: 100.1)
        #expect(field.news().splats.isEmpty)
    }

    @Test func aLobHitsTheTopWhereItWasAimedAndTheLooTakesOneFromTheMiddle() {
        var field = PlayField()
        field.put(field.lob(.goodOl, at: 0.2, by: 0))
        field.put(field.lob(.goodOl, at: 0.5, by: 0))
        for frame in 1...240 { field.advance(to: Double(frame) / 60) }
        let news = field.news()
        #expect(news.splats.map(\.x).sorted() == [0.2, 0.5])
        #expect(news.scored.count == 1)
    }

    @Test func theLastTouchWinsWhicheverOrderTheyArriveIn() {
        // Two people let go of the same thing at the same moment.
        let (mine, theirs) = (thing(n: 4, by: 0, vx: 1), thing(n: 4, by: 2, vx: -1))
        var (a, b) = (PlayField(), PlayField())
        for touch in [mine, theirs, thing(n: 3, by: 9)] { a.put(touch) }
        for touch in [theirs, thing(n: 3, by: 9), mine] { b.put(touch) }
        #expect(a.thing("0a1b2c3d") == theirs)
        #expect(b.thing("0a1b2c3d") == theirs)
        #expect(a.count == 1)
    }

    @Test func aHeldThingWaitsAndFallsWhenItsHolderGoes() {
        var field = PlayField()
        field.put(thing(by: 3, y: 0.2, held: true))
        field.advance(to: 5)
        #expect(field.spots[0].y == 0.2)
        #expect(!field.isMoving)
        field.letGo(except: Set(0..<9).subtracting([2]))
        #expect(field.spots[0].held)
        field.letGo(except: [0])
        field.advance(to: 15)
        #expect(field.spots[0].y > 0.8)
    }

    @Test(arguments: [(0.5, 0.2), (0.1, 0.6), (0.9, 0.05)])
    func aChuckReachesYourFinger(x: Double, y: Double) {
        var field = PlayField()
        let chucked = field.chuck(.pizza, to: x, y, by: 1)
        field.put(chucked)
        var nearest = 1.0
        for frame in 1...180 {
            field.advance(to: Double(frame) / 120)
            let spot = field.spots[0]
            nearest = min(nearest, ((spot.x - x) * (spot.x - x) + (spot.y - y) * (spot.y - y)).squareRoot())
        }
        #expect(nearest < 0.08)
    }

    @Test func onceYouHaveHadYourShareItsYourOwnOldestAgain() {
        var field = PlayField()
        field.put(PlayThing(id: "0000000a", kind: .goodOl, by: 1, x: 0.5, y: 0.5))
        let seats: Set = [0, 1, 2, 3, 4, 5, 6, 7]
        #expect(PlayField.share(of: 8) == 15)
        var first: String?
        for _ in 0..<25 {
            let thing = field.chuck(.goodOl, to: 0.5, 0.3, by: 0, among: seats)
            first = first ?? thing.id
            field.put(thing)
        }
        #expect(field.count == 16)
        #expect(field.thing("0000000a")?.n == 1)
        #expect(field.thing(first!)?.n == 2)
    }

    @Test func thirtyPeopleNeverFillItPastTheMostAndNewcomersGetRoom() {
        var field = PlayField()
        for seat in 0..<30 { for _ in 0..<70 { field.put(field.chuck(.goodOl, to: 0.5, 0.3, by: seat, among: Set(0...seat))) } }
        #expect(field.count <= PlayField.most)
        #expect(field.all(by: 29).count >= 4)
        // What people who have gone left behind goes first.
        let (here, before) = (Set(20..<30), field.all().filter { $0.by < 20 }.count)
        field.put(field.chuck(.goodOl, to: 0.5, 0.3, by: 40, among: here.union([40])))
        #expect(field.all().filter { $0.by < 20 }.count == before - 1)
    }

    @Test func nothingComesBackAfterAFlush() {
        var field = PlayField()
        let old = thing()
        field.put(old)
        field.flush(1)
        field.put(old)
        #expect(field.count == 0)
        field.put(field.chuck(.goodOl, to: 0.5, 0.3, by: 0))
        #expect(field.all().map(\.f) == [1])
    }

    @Test func whatYouThrewBeforeYouHadASeatIsYours() {
        var field = PlayField()
        for _ in 0..<9 { field.put(field.falling(.pizza, by: 0)) }
        field.sit(at: 4, among: 30, flushes: 2)
        #expect(field.all(by: 4).count == 4)
        #expect(field.all().allSatisfy { $0.f == 2 })
    }

    /// The pictures on the websites are taken again after each change to the app, and only change when it did.
    @Test func whatFallsForAPictureFallsTheSameEachTime() {
        func fall(_ start: UInt64) -> PlayThing {
            var chance = SameChance(start)
            return PlayField().falling(.pizza, by: 0, using: &chance)
        }
        #expect(fall(3) == fall(3))
        #expect(Set((0..<9).map { fall($0).x }).count == 9)
        #expect(Set((0..<9).map { fall($0).id }).count == 9)
    }

    @Test func youGrabTheNearestOneInReach() {
        var field = PlayField()
        field.put(thing("00000001", x: 0.2, y: 0.5))
        field.put(thing("00000002", x: 0.3, y: 0.5))
        #expect(field.nearest(to: 0.29, 0.5, in: (400, 800), reach: 40) == "00000002")
        #expect(field.nearest(to: 0.29, 0.6, in: (400, 800), reach: 40) == nil)
        let grabbed = field.touched("00000002", by: 5, at: 0.4, 0.4, held: true)
        #expect(grabbed.map { [$0.n, $0.by] } == [2, 5])
        #expect(field.touched("gone", by: 5, at: 0, 0, held: true) == nil)
    }

    @Test func reduceMotionGoesStraightToTheHeap() {
        var field = PlayField()
        field.put(thing(vx: 4, vy: -4))
        field.advance(to: 0.01, still: true)
        #expect(!field.isMoving)
        #expect(field.spots[0].y > 0.8)
    }

    /// The same shapes as api/src/room.ts, which refuses anything else.
    @Test func theWordsOnTheLine() throws {
        let put = String(decoding: try JSONEncoder.poopalz.encode(PlaySaid.put(thing(), chucked: true)), as: UTF8.self)
        #expect(put == #"{"chucked":true,"t":"put","thing":{"age":0,"by":0,"f":0,"held":false,"id":"0a1b2c3d","kind":"goodOl","n":1,"vx":0,"vy":0,"x":0.5,"y":0.5}}"#)
        #expect(String(decoding: try JSONEncoder.poopalz.encode(PlaySaid.bye), as: UTF8.self) == #"{"t":"bye"}"#)
        func heard(_ text: String) throws -> PlayHeard { try JSONDecoder.poopalz.decode(PlayHeard.self, from: Data(text.utf8)) }
        let people = #"[{"seat":0,"hue":0,"poo":true,"asleep":false,"name":"Riley","kind":"pizza"},{"seat":2,"hue":1,"poo":false,"asleep":true,"pal":"Riley"}]"#
        let here = [PlayPerson(seat: 0, poo: true, name: "Riley", kind: .pizza), PlayPerson(seat: 2, hue: 1, asleep: true, pal: "Riley")]
        #expect(try heard(#"{"t":"hi","you":2,"loo":"l1","f":3,"people":\#(people)}"#) == .hi(you: 2, loo: "l1", f: 3, people: here))
        #expect(try heard(#"{"t":"hi","you":2,"loo":"l1","f":3,"people":\#(people),"drop":"d1"}"#) == .hi(you: 2, loo: "l1", f: 3, people: here, drop: "d1"))
        #expect(try heard(#"{"t":"hi","you":0,"loo":"l1","f":0,"people":[{"seat":0,"hue":0,"poo":false,"asleep":false},{"seat":1,"hue":1,"poo":false,"asleep":false,"name":"Riley","host":true}],"late":"Riley"}"#)
            == .hi(you: 0, loo: "l1", f: 0, people: [PlayPerson(seat: 0), PlayPerson(seat: 1, hue: 1, name: "Riley", host: true)], late: "Riley"))
        #expect(try heard(#"{"t":"moved"}"#) == .moved)
        #expect(try heard(#"{"t":"who","people":\#(people)}"#) == .who(here))
        #expect(try heard(#"{"t":"hand","to":1}"#) == .hand(to: 1))
        #expect(try heard(#"{"t":"flush","by":1,"f":4}"#) == .flush(by: 1, f: 4))
        #expect(String(decoding: try JSONEncoder.poopalz.encode(PlaySaid.all([], to: nil)), as: UTF8.self) == #"{"t":"all","things":[]}"#)
        #expect(throws: DecodingError.self) { try heard(#"{"t":"later"}"#) }
        #expect(try heard(#"{"t":"react","name":"Riley","emoji":"🦄","at":"1970-01-01T00:00:00.000Z"}"#) == .react(name: "Riley", emoji: "🦄", at: Date(timeIntervalSince1970: 0)))
        #expect(try heard(#"{"t":"react","name":"Riley","emoji":"👀","picture":"p1","at":"1970-01-01T00:00:00.000Z"}"#) == .react(name: "Riley", emoji: Chosen(picture: "p1"), at: Date(timeIntervalSince1970: 0)))
        #expect(PlayThing.newID().count == 8)
    }

    /// Everybody can throw it about, and it stays what it is.
    @Test func anEmojiStaysTheSameInEveryHand() throws {
        var field = PlayField()
        let unicorn = field.chuck(.goodOl, emoji: "🦄", to: 0.5, 0.2, by: 0, among: [0, 1])
        field.put(unicorn)
        #expect(field.touched(unicorn.id, by: 1, at: 0.4, 0.4, held: true)?.emoji == "🦄")
        #expect(field.spots.map(\.emoji) == ["🦄"])
        #expect(try JSONDecoder.poopalz.decode(PlayThing.self, from: JSONEncoder.poopalz.encode(unicorn)).emoji == "🦄")
        let drawn = field.chuck(.goodOl, emoji: Chosen(picture: "p1"), to: 0.5, 0.2, by: 0, among: [0, 1])
        field.put(drawn)
        #expect(drawn.emoji == nil)
        #expect(field.touched(drawn.id, by: 1, at: 0.4, 0.4, held: true)?.picture == "p1")
        #expect(field.spots.contains { $0.picture == "p1" && $0.emoji == PooType.goodOl.emoji })
        let pizza = field.chuck(.pizza, to: 0.5, 0.2, by: 0, among: [0, 1])
        field.put(pizza)
        #expect(field.spots.contains { $0.id == pizza.id && $0.emoji == PooType.pizza.emoji })
    }

    @Test(arguments: ["🦄", "❤️", "👍🏽", "👨‍👩‍👧", "🇬🇧", "1️⃣"]) func isOneEmoji(_ text: String) { #expect(text.isOneEmoji) }
    @Test(arguments: ["", "a", "1", "🦄🦄", "🦄 ", "hi 🦄", "™"]) func isNotOneEmoji(_ text: String) { #expect(!text.isOneEmoji) }

    @Test func aPushCanPointAtSomebodyElsesScreen() {
        #expect(PushRoute(userInfo: ["kind": "drop", "dropId": "d2", "liveDropId": "d1"])?.liveDropID == "d1")
        #expect(PushRoute(userInfo: ["kind": "drop", "dropId": "d2"])?.liveDropID == nil)
        #expect(PushRoute(userInfo: ["kind": "late", "dropId": "d2"]) == PushRoute(kind: .late, dropID: "d2"))
    }

    @Test func whoeverIsMissingLetsGo() {
        var field = PlayField()
        field.put(PlayThing(id: "aaaaaaaa", kind: .goodOl, by: 1, x: 0.5, y: 0.5, held: true))
        field.put(PlayThing(id: "bbbbbbbb", kind: .goodOl, by: 2, x: 0.5, y: 0.5, held: true))
        field.letGo(except: [0, 2])
        #expect(field.thing("aaaaaaaa")?.held == false)
        #expect(field.thing("bbbbbbbb")?.held == true)
    }
}
