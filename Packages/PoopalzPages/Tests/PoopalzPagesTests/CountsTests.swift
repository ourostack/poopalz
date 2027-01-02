import Foundation
import PoopalzRules
import Testing
@testable import PoopalzPages

@Suite struct CountsTests {
    private static let sam = FakeHost.sam

    @Test func aVisitIsCountedAndWhatItToldIsKept() throws {
        var host = try Host(Self.sam)
        #expect(host.counted == ["opened", "first_app"])
        try host.life("background")
        host.now += 200_000
        try host.life("foreground")
        #expect(host.counted.count == 2, "A quick look at something else isn't another visit.")
        try host.life("background")
        host.now += 7 * 86_400_000
        try host.life("foreground")
        #expect(host.counted == ["opened", "first_app", "opened"], "News about coming back waits.")
        try host.life("background")
        host.now += 36_000_000
        try host.life("foreground")
        #expect(host.counted.dropFirst(3).sorted() == ["again_w1_app", "opened", "used_this_week"])
    }

    @Test(arguments: [nil, Value.flag(false)]) func itCountsUntilSomebodyTurnsItOff(choice: Value?) throws {
        #expect(try Host(Self.sam.merging(["poopalz.countingOff": choice].compactMapValues { $0 }) { $1 }).counted.first == "opened")
    }

    @Test func withItOffNothingIsReadKeptOrTold() throws {
        let host = try Host(Self.sam.merging(["poopalz.countingOff": .flag(true)]) { $1 })
        #expect(host.counted.isEmpty)
        #expect(!host.read.contains("poopalz.comingBack"))
        #expect(host.phone["poopalz.comingBack"] == nil)
    }

    @Test(arguments: ["damaged", "unsupported"]) func aChoiceItCantReadMayBeANo(trouble: String) throws {
        #expect(try Host(Self.sam, trouble: trouble).counted.isEmpty)
    }

    @Test func turningItOffStopsWhatIsOnItsWay() throws {
        var host = try Host(Self.sam, "settings", holds: "poopalz.comingBack")
        try host.tell(["type": "event", "event": "press", "id": "settings-telemetry"])
        #expect(host.phone["poopalz.countingOff"] == .flag(true))
        try host.letGo()
        #expect(host.counted.isEmpty)
        #expect(host.phone["poopalz.comingBack"] == nil)
    }

    /// Such as opening a review while the last count is still on its way.
    @Test func whatHappensAfterTurningItOffIsntToldEither() throws {
        let missing = Outcome.failed("missing"), off = Job.Work.read(setting: Settings.offKey), now = Date(timeIntervalSince1970: 1_800_000_000)
        for answersFirst in 0...1 {
            var counts = Counts()
            counts.add([.signupDone])
            #expect(counts.next() == off)
            if answersFirst == 1 { #expect(counts.answer(missing, now: now) != nil, "the first is on its way") }
            counts.turnedOff()
            counts.add([.sawReview])
            #expect(counts.answer(missing, now: now) == off, "it looks again before telling this one")
            #expect(counts.answer(.value(.flag(true), bytes: []), now: now) == nil && counts.next() == nil)
        }
    }

    @Test func somebodyWhoIsntInIsntCounted() throws {
        #expect(try Host([:]).counted.isEmpty)
        #expect(try Host(Self.sam.filter { $0.key != "poopalz.onboarded" }).counted.isEmpty)
    }

    /// Such as for a push. They come to it later.
    @Test func aStartNobodySawIsntAVisitUntilTheyLook() throws {
        var host = try Host(Self.sam, startsInTheBack: true)
        #expect(host.counted.isEmpty)
        host.now += 1_000
        try host.life("foreground")
        #expect(host.counted == ["opened", "first_app"])
    }

    @Test(arguments: [false, true]) func somebodyNewIsCountedOnceTheyreIn(isOff: Bool) throws {
        var it = try FakeHost("hello", phone: isOff ? ["poopalz.countingOff": .flag(true)] : [:])
        try it.press("hello-start")
        try it.askForCode()
        try it.letIn(#"{"proof":"made-up","foundBy":["email"]}"#)
        try it.type("Sam", in: "signin-name")
        try it.press("signin-join")
        #expect(it.counted.isEmpty)
        try it.answer(201, #"{"token":"made-up","id":"SAM","name":"Sam"}"#)
        #expect(it.counted == (isOff ? [] : ["signup_done"]))
        try it.answer(200, #"{"pals":[],"requests":[],"asked":[]}"#)
        try it.press("pal-solo")
        #expect(it.phone["poopalz.onboarded"] == .flag(true))
        #expect(it.counted == (isOff ? [] : ["signup_done", "opened", "first_app"]), "Also when they never come back.")
        try it.tell(["type": "life", "state": "foreground"])
        #expect(it.counted.count == (isOff ? 0 : 3))
    }

    @Test(arguments: [(false, ["signup_done"]), (true, [])]) func anAccountIsCountedOnceItsMade(isOff: Bool, counted: [String]) throws {
        var signIn = SignIn()
        #expect(signIn.takeCounts().isEmpty)
        var host = try Host(["poopalz.countingOff": .flag(isOff)], page: Joined())
        #expect(host.counted == counted)
        try host.life("foreground")
        #expect(host.counted == counted)
    }

    /// A page with one thing to count.
    private struct Joined: Page {
        var counts = [ProductEvent.signupDone]
        init() {}
        mutating func hear(_ event: Event, now: Date) -> Job? { nil }
        func page(now: Date) -> Node { Node("Stack", "joined") }
        mutating func takeCounts() -> [ProductEvent] {
            defer { counts = [] }
            return counts
        }
    }

    /// Answers every job as a phone that keeps everything does.
    private struct Host {
        private struct Reply: Decodable {
            struct Job: Decodable { var id: String, kind: String, input: Value }
            var jobs: [Job]?
        }

        var brain: Brain
        var now = 1_800_000_000_000
        var phone: [String: Value]
        var counted: [String] = [], read: [String] = []
        private let trouble: String?
        private var holds: String?, held: String?

        init(_ phone: [String: Value], _ path: String = "nowhere", trouble: String? = nil, holds: String? = nil, startsInTheBack: Bool = false, page: (any Page & Sendable)? = nil) throws {
            (self.phone, self.trouble, self.holds) = (phone, trouble, holds)
            brain = page.map { page in Brain { _, _, _ in page } } ?? Brain()
            let asked = try send(["type": "start", "link": "https://app.poopalz.com/\(path)"])
            // A host says so before it hands over any answer.
            if startsInTheBack { try life("background") }
            try answer(asked)
        }

        mutating func life(_ state: String) throws { try tell(["type": "life", "state": state]) }
        mutating func tell(_ message: [String: Any], bytes: [Data] = []) throws { try answer(send(message, bytes: bytes)) }

        /// Hands over the answer it was holding back, as it was when it was asked.
        mutating func letGo() throws {
            let id = try #require(held)
            (holds, held) = (nil, nil)
            try tell(["type": "answer", "id": id, "result": ["ok": false, "error": "missing"]])
        }

        private mutating func send(_ message: [String: Any], bytes: [Data] = []) throws -> [(Reply.Job, [Data])] {
            let json = try JSONSerialization.data(withJSONObject: message.merging(["v": 2, "now": now]) { $1 })
            let reply = try brain.reply(to: Packet(json: json, bytes: bytes))
            return try (JSONDecoder().decode(Reply.self, from: reply.json).jobs ?? []).map { ($0, reply.bytes) }
        }

        private mutating func answer(_ jobs: [(Reply.Job, [Data])]) throws {
            for (job, bytes) in jobs {
                let key = job.input["key"]?.text ?? ""
                var result: [String: Any] = ["ok": false, "error": "unsupported"], given: [Data] = []
                switch job.kind {
                case "setting-read":
                    read.append(key)
                    if key == holds {
                        held = job.id
                        continue
                    }
                    if let trouble, key == "poopalz.countingOff" {
                        result["error"] = trouble
                    } else if let value = phone[key] {
                        result = ["ok": true, "value": try JSONSerialization.jsonObject(with: JSONEncoder().encode(value), options: .fragmentsAllowed)]
                    } else {
                        result["error"] = "missing"
                    }
                case "setting-write":
                    phone[key] = job.input["value"]
                    result = ["ok": true, "value": NSNull()]
                case "setting-delete":
                    phone[key] = nil
                    result = ["ok": true, "value": NSNull()]
                case "request" where job.input["url"]?.text == "https://api.poopalz.com/v1/events":
                    let place = try #require(job.input["body"]?.number)
                    counted.append(try #require(JSONDecoder().decode([String: String].self, from: bytes[Int(place)])["name"]))
                    result = ["ok": true, "value": ["status": 204, "headers": [:] as [String: String], "body": 0] as [String: Any]]
                    given = [Data()]
                default: break
                }
                try tell(["type": "answer", "id": job.id, "result": result], bytes: given)
            }
        }
    }
}
