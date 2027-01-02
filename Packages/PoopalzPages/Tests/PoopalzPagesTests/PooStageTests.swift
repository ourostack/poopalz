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

    /// You can come back from the loo just as he nods off, or when he already has.
    @Test(arguments: Array(stride(from: 40.0, through: 62, by: 0.5))) func sleepNeverTakesTheQuestion(away: Double) {
        var stage = settled()
        watch(&stage, start + 20, start + away)
        stage.hear(.gone, now: start + away)
        let back = start + away + 5
        stage.hear(.show(sam(.init(isAsking: true))), now: back)
        watch(&stage, back, back + 3)
        #expect(stage.state.says == PooStage.question)
        #expect(stage.state.spoken != "Your poo is asleep.")
        watch(&stage, back + 3, back + 40)
        #expect(stage.state.says == PooStage.question)
    }

    /// It can come up as a pal walks in, while they're here or as they leave.
    @Test(arguments: [1.5, 2.5, 4, 10, 25, 35]) func noVisitTakesTheQuestion(after: Double) {
        var stage = settled()
        stage.hear(.show(sam(.init(news: [been("Felix", 6)]))), now: start + 20)
        var heard = watch(&stage, start + 20, start + 20 + after)
        stage.hear(.show(sam(.init(isAsking: true))), now: start + 20 + after)
        heard += watch(&stage, start + 20 + after, start + 80)
        #expect(heard.contains { $0.contains("Felix") }, "he still tells you")
        #expect(stage.state.says == PooStage.question)
    }

    // MARK: Pals who have been

    private func been(_ name: String, _ minutes: Double) -> PooStage.Around.News { .init(name: name, kind: .stanky, at: (start - minutes * 60) * 1000) }

    private func said(_ name: String, in heard: [String]) -> Bool { heard.contains { $0.contains(name) } }

    @Test func heTellsEachVisitOnce() throws {
        var stage = settled()
        // A day old isn't news.
        let news = [been("Felix", 6), been("Maya", 24 * 60)]
        stage.hear(.show(sam(.init(news: news))), now: start + 20)
        #expect(try keeps(stage).told == news[0].at)
        let heard = watch(&stage, start + 20, start + 60)
        #expect(said("Felix", in: heard) && !said("Maya", in: heard))
        // The page hasn't caught up yet, and he comes in again.
        stage.hear(.gone, now: start + 60)
        stage.hear(.show(sam(.init(news: news))), now: start + 1000)
        #expect(!said("Felix", in: watch(&stage, start + 1000, start + 1040)))
    }

    @Test func aMadeUpVisitHidesNobodyReal() throws {
        var stage = settled(), felix = been("Felix", 6)
        felix.isMadeUp = true
        stage.hear(.show(sam(.init(news: [felix]))), now: start + 20)
        #expect(try keeps(stage).told == nil && keeps(stage).toldMadeUp == felix.at)
        stage.hear(.show(sam(.init(news: [been("Kim", 30)]))), now: start + 60)
        #expect(try keeps(stage).told == been("Kim", 30).at)
    }

    @Test func newsWaitsForTheQuestionAndForSomebodyNew() {
        for busy in [PooStage.Around(isAsking: true, news: [been("Felix", 6)]), .init(isFirst: true, news: [been("Felix", 6)])] {
            var stage = PooStage()
            stage.hear(.show(sam(busy)), now: start)
            #expect(!said("Felix", in: watch(&stage, start, start + 30)))
            stage.hear(.show(sam(.init(news: busy.news))), now: start + 30)
            #expect(said("Felix", in: watch(&stage, start + 30, start + 70)))
        }
    }

    /// What's written in the window while a pal is there keeps up with the clock.
    @Test func howLongAgoKeepsUp() {
        var stage = PooStage(), words: Set<String> = []
        stage.hear(.show(sam(.init(news: [been("Felix", 6), been("Maya", 7), been("Lee", 8)]))), now: start + 30)
        for now in stride(from: start + 30, to: start + 150, by: 0.5) {
            for case .text(let text) in stage.frame(now: now, points: 1)?.items ?? [] { words.insert(text.text) }
        }
        #expect(words.contains { $0.contains("6m ago") } && words.contains { $0.contains("9m ago") }, "\(words)")
    }

    // MARK: What he remembers

    private func keeps(_ stage: PooStage) throws -> PooStage.Keeps { try JSONDecoder().decode(PooStage.Keeps.self, from: Data(#require(stage.keeps).utf8)) }

    @Test func heWaitsForWhatHeRemembersAndCarriesItOn() throws {
        var stage = PooStage(), before = Show.Memory()
        (before.said, before.wasPoked, before.brush) = (["hello.morning": [0, 1]], true, 2)
        stage.hear(.show(sam(.init(isReading: true))), now: start)
        #expect(stage.frame(now: start, points: 1) == nil && stage.state.next == nil)
        stage.hear(.show(sam(.init(memory: before))), now: start + 1)
        #expect(!watch(&stage, start + 1, start + 20).isEmpty)
        let now = try keeps(stage).memory
        #expect(now.said["hello.morning"]?.prefix(2) == [0, 1] && now.said["hello.morning"]?.count == 3 && now.wasPoked && now.brush >= 2)
    }

    /// The phone couldn't say until he had already been talking.
    @Test func whatComesLateGoesBehindWhatHesSaidSince() throws {
        var stage = settled(), before = Show.Memory()
        let said = try keeps(stage).memory
        before.said = ["hello.night": [3]]
        stage.hear(.show(sam(.init(memory: before))), now: start + 20)
        let both = try keeps(stage).memory
        #expect(both.said["hello.night"] == [3] && both.said["hello.morning"] == said.said["hello.morning"])
        // Only once, or an old one would undo what he has said since.
        before.said = ["hello.night": [5]]
        stage.hear(.show(sam(.init(memory: before))), now: start + 25)
        watch(&stage, start + 25, start + 30)
        #expect(try keeps(stage).memory.said["hello.night"] == [3])
    }

    @Test func leavingKeepsWhatHeHasOnlyJustSaid() {
        var stage = PooStage()
        stage.hear(.show(sam), now: start)
        #expect(stage.keeps == nil)
        stage.hear(.gone, now: start + 0.5)
        #expect(stage.keeps != nil)
    }

    /// 1 January 2027 where they are, which is still the day before in UTC.
    @Test func aSpecialDaysLineIsSaidOnceEver() throws {
        let day = 1_798_761_600.0 - 3600, line = try #require(Show.special(on: Date(timeIntervalSince1970: 1_798_800_000)))
        func owner(_ around: PooStage.Around = .init()) -> PooStage.Owner { .init(name: "Sam", kind: "goodOl", isAlone: false, isStill: false, zone: 7200, around: around.written) }
        func spins(_ stage: inout PooStage, _ from: Double) -> [String] {
            var heard: [String] = []
            for (spin, kind) in [PooType.stanky, .splash, .goodOl].enumerated() {
                let at = from + Double(spin) * 10
                stage.hear(.touch, now: at)
                stage.hear(.turn(kind, by: 90, speed: 200), now: at)
                stage.hear(.land(kind), now: at + 1)
                if stage.state.says == line.replacing(" I ", with: " I\u{A0}") { heard.append(line) }
                heard += watch(&stage, at + 1, at + 9).filter { $0 == line.replacing(" I ", with: " I\u{A0}") }
            }
            return heard
        }
        var stage = PooStage()
        // A spin from before he's in doesn't use it up.
        stage.hear(.show(owner(.init(isReading: true))), now: day - 2)
        stage.hear(.land(.beer), now: day - 1)
        stage.hear(.show(owner()), now: day)
        watch(&stage, day, day + 12)
        #expect(spins(&stage, day + 12).count == 1)
        #expect(try keeps(stage).special == line)
        var later = PooStage()
        later.hear(.show(owner(.init(special: line))), now: day)
        watch(&later, day, day + 12)
        #expect(spins(&later, day + 12).isEmpty)
    }

    @Test func heSaysWhoHeIsToSomebodyNew() {
        var stage = PooStage()
        stage.hear(.show(sam(.init(isFirst: true))), now: start)
        #expect(watch(&stage, start, start + 3).first == "Hi, Sam! I’m your poo. Give me a spin.")
    }

    /// A page that came after the one he told hears it again, and a frame doesn't carry it every time.
    @Test func whatHeKeepsIsSentWhenItsNewOrHesShown() throws {
        var stage = PooStage()
        func tell(_ type: String, _ now: Double) throws -> Bool {
            let json = try stage.reply(to: Data(#"{"type":"\#(type)","now":\#(now),"name":"Sam","kind":"goodOl"}"#.utf8)).json
            return try #require(JSONSerialization.jsonObject(with: json) as? [String: Any])["keeps"] != nil
        }
        #expect(try !tell("show", start))
        #expect(try tell("gone", start + 1))
        #expect(try tell("show", start + 2))
        #expect(try !tell("frame", start + 2.1))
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
