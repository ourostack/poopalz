import Foundation
import PagesDoor
import Testing
@testable import PoopalzPages
@testable import PoopalzRules

@Suite struct PooStageTests {
    /// Ten in the morning on a day with nothing special about it.
    private let start = 1_799_834_400.0
    private let sam = PooStage.Owner(name: "Sam", kind: "goodOl", isAlone: false, isStill: false, zone: 0)

    /// Draws him every tenth of a second from one time to another, as a screen would, and says everything he said.
    @discardableResult private func watch(_ stage: inout PooStage, _ from: Double, _ to: Double) -> [String] {
        var heard: [String] = [], sayings = stage.state.sayings
        for now in stride(from: from, through: to, by: 0.1) {
            _ = stage.frame(now: now, points: 1)
            if stage.state.sayings != sayings { heard.append(stage.state.says) }
            sayings = stage.state.sayings
        }
        return heard
    }

    @Test func heSaysHelloAndAnswersAPoke() {
        var stage = PooStage()
        #expect(stage.frame(now: start, points: 1) == nil)
        stage.hear(.show(sam), now: start)
        #expect(!watch(&stage, start, start + 8).isEmpty)
        let thumps = stage.state.thumps
        stage.hear(.poke(x: 0, y: 20), now: start + 8)
        watch(&stage, start + 8, start + 9)
        #expect(stage.state.thumps > thumps)
    }

    /// His time stops while nobody can see him, and only after ten minutes does he come in again.
    @Test func heCarriesOnWhenYouComeBack() {
        var stage = PooStage()
        stage.hear(.show(sam), now: start)
        watch(&stage, start, start + 10)
        let was = stage.frame(now: start + 10, points: 1)
        stage.hear(.gone, now: start + 10)
        #expect(stage.state.next == nil)
        stage.hear(.show(sam), now: start + 15)
        #expect(stage.frame(now: start + 15, points: 1) == was)
        stage.hear(.gone, now: start + 15)
        stage.hear(.show(sam), now: start + 700)
        #expect(stage.frame(now: start + 700, points: 1) != was)
        #expect(!watch(&stage, start + 700, start + 708).isEmpty)
    }

    /// A screen dates a frame by when it's shown, which can be before the poke that asked for it.
    @Test func aFrameFromJustBeforeKeepsHisAnswer() {
        var stage = PooStage()
        stage.hear(.show(sam), now: start)
        watch(&stage, start, start + 20)
        var now = start + 20
        let sayings = stage.state.sayings
        while stage.state.sayings == sayings, now < start + 120 { now += 1; stage.hear(.poke(x: 0, y: 20), now: now) }
        let says = stage.state.says
        #expect(stage.state.sayings > sayings && says != "")
        _ = stage.frame(now: now - 0.02, points: 1)
        _ = stage.frame(now: now + 0.1, points: 1)
        #expect(stage.state.says == says)
        // And a clock that's set back doesn't stop him.
        _ = stage.frame(now: now - 3600, points: 1)
        #expect(!watch(&stage, now - 3600, now - 3480).isEmpty)
    }

    // MARK: What they do on the page

    private func sam(_ around: PooStage.Around) -> PooStage.Owner {
        PooStage.Owner(name: "Sam", kind: "goodOl", isAlone: false, isStill: false, zone: 0, around: around.written)
    }

    /// On the screen for twenty seconds, with nothing going on.
    private func settled() -> PooStage {
        var stage = PooStage()
        stage.hear(.show(sam), now: start)
        watch(&stage, start, start + 20)
        return stage
    }

    @Test func heReadsAlongAndHasAWordAboutYours() {
        var stage = settled()
        func says(_ around: PooStage.Around, _ now: Double) -> [String] {
            let sayings = stage.state.sayings
            stage.hear(.show(sam(around)), now: now)
            return (stage.state.sayings > sayings ? [stage.state.says] : []) + watch(&stage, now, now + 0.5)
        }
        #expect(!says(.init(letters: 0), start + 20).isEmpty)
        #expect(says(.init(letters: 9, hasWords: true), start + 22).isEmpty)
        #expect(!says(.init(hasWords: true), start + 24).isEmpty)
        // Writing nothing isn't worth a word.
        _ = says(.init(letters: 0), start + 30)
        #expect(says(.init(), start + 40).isEmpty)
    }

    @Test func heHasViewsOnSomeOfTheOtherLines() {
        var stage = settled(), sayings = stage.state.sayings, now = start + 20, rolls = 0
        while stage.state.sayings == sayings, rolls < 10 {
            (rolls, now) = (rolls + 1, now + 0.01)
            stage.hear(.show(sam(.init(rolls: rolls))), now: now)
        }
        #expect(stage.state.sayings > sayings)
        // Sending one starts the count again, which is nobody asking for another.
        sayings = stage.state.sayings
        for _ in 0..<10 { now += 0.01; stage.hear(.show(sam), now: now) }
        #expect(stage.state.sayings == sayings)
    }

    @Test func hePointsAtTheQuestionUntilItsAnswered() {
        var stage = settled()
        stage.hear(.show(sam(.init(isAsking: true))), now: start + 20)
        #expect(stage.state.says == PooStage.question)
        stage.hear(.show(sam), now: start + 25)
        #expect(stage.state.says == "Lovely. Where were we?")
        stage.hear(.show(sam(.init(isAsking: true))), now: start + 30)
        stage.hear(.show(sam(.init(isHeld: true))), now: start + 35)
        #expect(stage.state.says == "Where were we?")
    }

    /// It comes up while you're in the loo, and can go while the app is away.
    @Test func heCatchesUpOnTheQuestionWhenHesBack() {
        var stage = settled()
        stage.hear(.gone, now: start + 20)
        stage.hear(.show(sam(.init(isAsking: true))), now: start + 25)
        #expect(stage.state.says == PooStage.question)
        stage.hear(.gone, now: start + 30)
        stage.hear(.show(sam), now: start + 35)
        #expect(stage.state.says == "Where were we?")
        stage.hear(.gone, now: start + 40)
        stage.hear(.show(sam(.init(isAsking: true))), now: start + 1000)
        #expect(watch(&stage, start + 1000, start + 1003).contains(PooStage.question))
    }

    @Test func thePhoneRestsOnceHesFastAsleep() {
        var stage = PooStage()
        stage.hear(.show(sam), now: start)
        #expect(stage.state.next == 0)
        watch(&stage, start, start + 1800)
        #expect(stage.state.next == nil)
        stage.hear(.touch, now: start + 1800)
        #expect(stage.state.next != nil)
    }

    /// Reads every number of each frame back as Android and the browser do, so a change on one side alone is noticed.
    @Test func aFrameIsTheSameOnTheOtherSideOfTheDoor() throws {
        func tell(_ json: String) throws -> Packet {
            let message = Data(json.utf8)
            message.copyBytes(to: pooRoom(Int32(message.count)), count: message.count)
            let count = pooOn(Int32(message.count))
            return try #require(count < 0 ? nil : Packet(framed: Data(bytes: pooReply(), count: Int(count))))
        }
        var stage = PooStage()
        stage.hear(.show(sam), now: start)
        _ = try tell(#"{"type":"show","now":\#(start),"name":"Sam","kind":"goodOl","isAlone":false,"isStill":false,"zone":0}"#)
        for now in stride(from: start + 0.1, to: start + 6, by: 0.1) {
            let packet = try tell(#"{"type":"frame","now":\#(now),"points":1}"#)
            let drawn = stage.frame(now: now, points: 1)
            let frame = try #require(drawn).items.filter { if case .shape(let shape) = $0 { shape.opacity > 0 } else { true } }
            var reader = Reader(numbers: packet.bytes[0])
            #expect(reader.path() == Show.window.steps.count)
            reader.skip(2)
            var items = 0, words: [Int] = []
            while !reader.isDone {
                let isWords = reader.next() == 1
                reader.skip(7)
                if isWords {
                    words.append(Int(reader.next()))
                    reader.skip(3)
                    reader.stroke()
                } else {
                    if reader.next() == 1 { _ = reader.path() }
                    guard case .shape(let shape) = frame[items] else { Issue.record("words, not a shape"); return }
                    #expect(reader.path() == shape.path.steps.count)
                    reader.fill()
                    reader.stroke()
                }
                items += 1
            }
            #expect(items == frame.count && reader.at == packet.bytes[0].count)
            let reply = try #require(JSONSerialization.jsonObject(with: packet.json) as? [String: Any])
            #expect((reply["words"] as? [String])?.count == words.count && words == Array(words.indices))
        }
        #expect(pooOn(0) == -1)
    }

    private struct Reader {
        var numbers: Data, at = 0
        var isDone: Bool { at >= numbers.count }

        mutating func next() -> Float {
            defer { at += 4 }
            return Float(bitPattern: numbers[at..<at + 4].reversed().reduce(0) { $0 << 8 | UInt32($1) })
        }
        mutating func skip(_ count: Int) { at += 4 * count }
        mutating func path() -> Int {
            let steps = Int(next())
            for _ in 0..<steps { skip([2, 2, 6, 0][Int(next())]) }
            return steps
        }
        mutating func fill() {
            let kind = Int(next())
            skip([0, 2, 4, 3][kind])
            if kind > 1 { skip(3 * Int(next())) }
        }
        mutating func stroke() { if next() == 1 { skip(3) } }
    }
}
