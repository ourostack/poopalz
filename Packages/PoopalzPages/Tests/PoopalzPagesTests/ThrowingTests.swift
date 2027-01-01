import Foundation
import PagesDoor
import Testing
@testable import PoopalzPages

@Suite struct ThrowingTests {
    private var throwing = Throwing()

    private static func room(_ id: String = "1", kind: String = "spicy", start: String = "rain", landed: Bool = false, over: Bool = false) -> Throwing.Happened {
        .show(Throwing.Room(id: id, kind: kind, seat: "0", seats: ["0", "1"], start: start, hasLanded: landed, isOver: over), width: 400, height: 400, isStill: false)
    }

    /// Draws every frame between two times, and keeps what the page is told.
    @discardableResult private mutating func run(_ from: Double, _ to: Double) -> (scene: Throwing.Scene, news: [Throwing.Scene.News]) {
        var (scene, news) = (throwing.hear(.frame, now: from), [Throwing.Scene.News]())
        for time in stride(from: from, through: to, by: 1.0 / 60) {
            scene = throwing.hear(.frame, now: time)
            news += scene.news
        }
        return (scene, news)
    }

    private func count(_ scene: Throwing.Scene, _ emoji: String) -> Int {
        scene.sprites.count { scene.emoji[$0.emoji] == emoji }
    }

    @Test mutating func aFewRainDownAndThenItRests() {
        #expect(throwing.hear(Self.room(), now: 100).isMoving)
        let scene = run(100, 115).scene
        #expect((count(scene, "🔥"), count(scene, "💩"), count(scene, "🚽")) == (5, 4, 1))
        #expect(!scene.isMoving && scene.value == "9 on the screen" && scene.tag == nil)
        // The page drawn again, or a sheet over it, changes nothing.
        #expect(throwing.hear(Self.room(), now: 500).sprites.count == 10)
        // Another loo does.
        #expect(throwing.hear(Self.room("2"), now: 501).sprites.count == 2)
    }

    @Test mutating func aTapChucksOneAndAHeldFingerPours() {
        throwing = Self.visited()
        #expect(throwing.hear(.down(x: 200, y: 50), now: 10).buzz == .light)
        #expect(throwing.hear(.up(x: 200, y: 50), now: 10.1).value == "6 on the screen")
        #expect(run(10.1, 11).scene.value == "6 on the screen")
        _ = throwing.hear(.down(x: 200, y: 50), now: 30)
        #expect(run(30, 30.27).scene.value == "7 on the screen")
        #expect(run(30.28, 31.01).scene.value == "14 on the screen")
        _ = throwing.hear(.lost, now: 31.01)
        #expect(run(31.02, 32).scene.value == "14 on the screen")
    }

    @Test mutating func oneIsGrabbedAndFlungInTheLoo() {
        throwing = Self.visited()
        let at = throwing.hear(.frame, now: 20).sprites[0]
        #expect(throwing.hear(.down(x: at.x, y: at.y), now: 20).buzz == .medium)
        for step in 1...10 { _ = throwing.hear(.move(x: at.x + (200 - at.x) * Double(step) / 10, y: at.y - (at.y - 100) * Double(step) / 10), now: 20 + Double(step) * 0.016) }
        let lifted = throwing.hear(.frame, now: 20.16)
        #expect(lifted.sprites.last?.isLifted == true && lifted.value == "5 on the screen")
        // Rests over the 🚽 before it's let go, so it drops straight in.
        _ = throwing.hear(.up(x: 200, y: 100), now: 21)
        let (scene, news) = run(21, 23)
        #expect(news == [.init(name: "scored", count: 1)])
        #expect(scene.value == "4 on the screen, 1 in the loo" && scene.tag?.words == "1")
    }

    /// It goes the way the finger was going, and no finger still for a while flings.
    @Test(arguments: [(0.01, true), (0.2, false)]) mutating func aFlingTakesItsSpeedFromTheFinger(rests: Double, flies: Bool) {
        throwing = Self.visited()
        let at = throwing.hear(.frame, now: 20).sprites[0]
        _ = throwing.hear(.down(x: at.x, y: at.y), now: 20)
        for step in 1...6 { _ = throwing.hear(.move(x: at.x, y: at.y - Double(step) * 10), now: 20 + Double(step) * 0.016) }
        _ = throwing.hear(.up(x: at.x, y: at.y - 60), now: 20.096 + rests)
        let scene = throwing.hear(.frame, now: 20.2 + rests)
        #expect(scene.sprites.last.map { $0.y < at.y - 90 } == flies)
    }

    @Test mutating func theFifthTapShowsWhatTheLooIsFor() {
        throwing = Self.visited()
        for tap in 0..<5 {
            _ = throwing.hear(.chuck, now: 10 + Double(tap) * 3)
            #expect(run(10 + Double(tap) * 3, 12.9 + Double(tap) * 3).news.count == (tap == 4 ? 1 : 0))
        }
    }

    @Test mutating func twentyFiveInFlushItAndItStaysOpen() {
        throwing = Self.visited()
        var news: [Throwing.Scene.News] = []
        for lob in 0..<25 {
            _ = throwing.hear(.lob, now: 10 + Double(lob) * 3)
            news += run(10 + Double(lob) * 3, 12.9 + Double(lob) * 3).news
        }
        #expect(news.map(\.name) == Array(repeating: "scored", count: 24) + ["full"] && news.last?.count == 25)
        let scene = throwing.hear(.frame, now: 100)
        #expect(scene.value == "0 on the screen, 25 in the loo" && !scene.isMoving)
        #expect(throwing.hear(.chuck, now: 101).value == "1 on the screen, 25 in the loo")
    }

    @Test mutating func aFlushTakesEverythingAndEndsIt() {
        throwing = Self.visited()
        _ = throwing.hear(.down(x: 200, y: 20), now: 10)
        let scene = throwing.hear(Self.room(start: "toss", over: true), now: 10.5)
        #expect(scene.isMoving && scene.sprites.count == 7 && scene.value == "0 on the screen")
        #expect(run(10.5, 12).scene.sprites.count == 1)
        #expect(throwing.hear(.chuck, now: 13).sprites.count == 1)
    }

    @Test mutating func oneThatLandedThrowsFiveOfIt() {
        _ = throwing.hear(Self.room(kind: "warning"), now: 0)
        run(0, 2)
        _ = throwing.hear(Self.room(kind: "giant", landed: true), now: 2)
        #expect(count(run(2, 3).scene, "🐘") == 5)
    }

    @Test func itAllGoesThroughTheDoor() throws {
        func tell(_ json: String) throws -> Packet? {
            Array(json.utf8).withUnsafeBufferPointer { _ = UnsafeMutableBufferPointer(start: playRoom(Int32($0.count)), count: $0.count).initialize(from: $0) }
            let count = playOn(Int32(json.utf8.count))
            return count < 0 ? nil : Packet(framed: Data(bytes: playReply(), count: Int(count)))
        }
        #expect(try tell(#"{"type":"show","now":1}"#) == nil)
        _ = try tell(#"{"type":"show","now":1,"width":400,"height":300,"still":true,"room":{"id":"door","kind":"beer","seat":"0","seats":["0"],"start":"rain"}}"#)
        let reply = try #require(try tell(#"{"type":"frame","now":3}"#))
        let scene = try #require(JSONSerialization.jsonObject(with: reply.json) as? [String: Any])
        #expect(scene["value"] as? String == "9 on the screen" && Set(scene["emoji"] as? [String] ?? []) == ["🍺", "💩", "🚽"])
        #expect(reply.bytes.map(\.count) == [10 * 36])
    }

    /// A visitor's five have flown up and come to rest.
    private static func visited() -> Throwing {
        var throwing = Throwing()
        _ = throwing.hear(room(start: "toss"), now: 0)
        for frame in 0...540 { _ = throwing.hear(.frame, now: Double(frame) / 60) }
        return throwing
    }
}
