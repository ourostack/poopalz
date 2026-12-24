import Foundation
import Testing
@testable import PoopalzCore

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
        #expect(here.spots == late.spots)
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
        field.letGo(seat: 2)
        #expect(field.spots[0].held)
        field.letGo(seat: 3)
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

    @Test func aFullScreenChucksTheOldestAgain() {
        var field = PlayField()
        for _ in 0..<(PlayField.most + 25) { field.put(field.chuck(.goodOl, to: 0.5, 0.3, by: 0)) }
        #expect(field.count == PlayField.most)
        #expect(field.all().filter { $0.n == 2 }.count == 25)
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
        #expect(put == #"{"chucked":true,"t":"put","thing":{"age":0,"by":0,"held":false,"id":"0a1b2c3d","kind":"goodOl","n":1,"vx":0,"vy":0,"x":0.5,"y":0.5}}"#)
        #expect(String(decoding: try JSONEncoder.poopalz.encode(PlaySaid.bye), as: UTF8.self) == #"{"t":"bye"}"#)
        func heard(_ text: String) throws -> PlayHeard { try JSONDecoder.poopalz.decode(PlayHeard.self, from: Data(text.utf8)) }
        #expect(try heard(#"{"t":"hi","you":1,"kind":"pizza","people":[{"seat":0,"name":"Riley"},{"seat":2}]}"#) == .hi(you: 1, kind: .pizza, people: [PlayPerson(seat: 0, name: "Riley"), PlayPerson(seat: 2)]))
        #expect(try heard(#"{"t":"too","seat":1,"name":"Jordan","kind":"spicy"}"#) == .too(PlayPerson(seat: 1, name: "Jordan"), .spicy))
        #expect(try heard(#"{"t":"left","seat":1}"#) == .left(seat: 1))
        #expect(throws: DecodingError.self) { try heard(#"{"t":"later"}"#) }
        #expect(PlayThing.newID().count == 8)
    }

    @Test func aPushCanPointAtSomebodyElsesScreen() {
        #expect(PushRoute(userInfo: ["kind": "drop", "dropId": "d2", "liveDropId": "d1"])?.liveDropID == "d1")
        #expect(PushRoute(userInfo: ["kind": "drop", "dropId": "d2"])?.liveDropID == nil)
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
