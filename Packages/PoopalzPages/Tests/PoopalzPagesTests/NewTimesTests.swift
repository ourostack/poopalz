import Foundation
import PoopalzRules
import Testing
@testable import PoopalzPages

/// A changed time gets to your pals, whatever page is open.
@Suite struct NewTimesTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let list = "poopalz.toMove.sam"

    @Test func eachDropGetsTheSavedTimeAndIsCrossedOffOnceTheServerHasIt() throws {
        let one = entry(-60, drop: "drop-1"), two = entry(-120, drop: nil), other = entry(-180, drop: "drop-3")
        var app = try App([one, two, other], owed: [one, two])
        #expect(app.asked == ["/v1/drops/drop-1 07:59"])
        try app.answer("200")
        #expect(app.phone.settings[list] == nil)
        try app.again()
        #expect(app.asked.count == 1, "nothing is owed any more")
    }

    @Test(arguments: [("offline", true), ("500", true), ("401", true), ("404", false)])
    func itsKeptWhileTryingAgainMayHelp(answer: String, isKept: Bool) throws {
        let mine = entry(-60, drop: "drop-1")
        var app = try App([mine], owed: [mine])
        try app.answer(answer)
        #expect(app.asked.count == 1 && (app.phone.settings[list] != nil) == isKept)
        try app.again()
        #expect(app.asked.count == (isKept ? 2 : 1))
        if isKept { try app.answer("200") }
        #expect(app.phone.settings[list] == nil)
    }

    /// The old time is on its way while it's changed again in How'd it go?
    @Test(arguments: [false, true]) func aTimeChangedMeanwhileGoesNextAndNeverAlongside(isClosed: Bool) throws {
        let mine = entry(-60, drop: "drop-1")
        var app = try App([mine], owed: [mine])
        try app.press("log")
        try app.move(mine)
        if isClosed {
            try app.press("how-done")
            try app.press("back")
            try app.press("log")
        }
        try app.again()
        #expect(app.asked == ["/v1/drops/drop-1 07:59"], "one at a time")
        try app.answer("200")
        #expect(app.asked == ["/v1/drops/drop-1 07:59", "/v1/drops/drop-1 06:59"])
        #expect(!app.phone.asked.contains("setting-delete \(list)"), "it was owed all along, should the app close")
        try app.answer("200")
        #expect(app.asked.count == 2 && app.phone.settings[list] == nil)
    }

    @Test func aChangeGoesAtOnceAndTheNextOneTriesAgainWithYourLogClosed() throws {
        let mine = entry(-60, drop: "drop-1")
        var app = try App([mine], owed: [])
        try app.press("log")
        try app.move(mine)
        #expect(app.asked == ["/v1/drops/drop-1 06:59"])
        try app.press("how-done")
        try app.press("back")
        try app.answer("offline")
        try app.again()
        #expect(app.asked == ["/v1/drops/drop-1 06:59", "/v1/drops/drop-1 06:59"])
    }

    /// Two pages write in the same list, so one can save it without what the other just put there.
    @Test func oneThatALaterSaveLostIsPutBack() {
        let mine = entry(-60, drop: "drop-1")
        var phone = Self.phone([mine], owed: []), times = NewTimes()
        times.hear(Event(id: "how", name: "news", value: .fields([NewTimes.news: .text(mine.id.uuidString)])))
        var next = times.takeJob()
        while let job = next, let answer = phone.answer(job) { next = times.answer(job.id, answer) }
        #expect(phone.settings[list] == .list([.text(mine.id.uuidString)]))
        #expect(next != nil, "it's asking the server")
    }

    @Test func crossingOneOffKeepsWhatAPageIsPuttingInTheListRightNow() {
        let one = entry(-60, drop: nil), two = entry(-120, drop: "drop-2"), new = entry(-180, drop: "drop-3")
        var phone = Self.phone([one, two, new], owed: [one, two]), times = NewTimes()
        times.goThrough()
        var next = times.takeJob(), isTold = false
        while let job = next, let answer = phone.answer(job) {
            if !isTold, phone.asked.filter({ $0 == "setting-read \(list)" }).count == 2 {
                isTold = true
                times.hear(Event(id: "how", name: "news", value: .fields([NewTimes.news: .text(new.id.uuidString)])))
            }
            next = times.answer(job.id, answer)
        }
        #expect(phone.settings[list] == .list([two, new].map { .text($0.id.uuidString) }))
    }

    /// It closes every page, and the old time is still on its way.
    @Test func aLinkToYourLogNeverLetsTwoGoAtOnce() throws {
        let mine = entry(-60, drop: "drop-1")
        var app = try App([mine], owed: [mine])
        try app.link("log")
        try app.move(mine)
        try app.press("how-done")
        try app.press("back")
        #expect(app.asked == ["/v1/drops/drop-1 07:59"], "one at a time")
        try app.answer("200")
        try app.answer("200")
        #expect(app.asked == ["/v1/drops/drop-1 07:59", "/v1/drops/drop-1 06:59"] && app.phone.settings[list] == nil)
    }

    /// The page has closed before the phone said the log is saved.
    @Test func goingBackDuringTheSaveLosesNothing() throws {
        let mine = entry(-60, drop: "drop-1")
        var app = try App([mine], owed: [])
        try app.press("log")
        app.backDuringSave = true
        try app.move(mine)
        #expect(!app.backDuringSave && app.asked == ["/v1/drops/drop-1 06:59"])
    }

    /// It may be on its way with the old time.
    @Test(arguments: [false, true]) func oneStillInTheOutboxStaysOwed(isLocked: Bool) throws {
        let mine = entry(-60, drop: nil)
        let app = try App([mine], owed: [mine]) {
            if isLocked { $0.refuses["outbox-sam.json"] = "locked" } else { $0.files["outbox-sam.json"] = Data(#"{"items":[{"id":"key","logEntry":"\#(mine.id.uuidString)"}]}"#.utf8) }
        }
        #expect(app.asked == [] && app.phone.settings[list] == .list([.text(mine.id.uuidString)]))
    }

    @Test func aLogThatCantBeReadLosesNothing() throws {
        let mine = entry(-60, drop: "drop-1")
        var app = try App([mine], owed: [mine]) { $0.refuses["gut-log.json"] = "locked" }
        #expect(app.asked == [] && app.phone.settings[list] != nil)
        app.phone.refuses = [:]
        try app.again()
        #expect(app.asked.count == 1)
    }

    /// Somebody else was here, so it isn't in the main one.
    @Test func aLogThatWasPutAsideCountsToo() throws {
        let mine = entry(-60, drop: "drop-1")
        let app = try App([], owed: [mine]) { $0.files["gut-log-sam.json"] = FakePhone.saved(GutLog(entries: [mine])) }
        #expect(app.asked.count == 1)
    }

    /// What they had is being erased, so nothing of it may be written again. The old one still counts as on its way when they're back.
    @Test func nothingGoesOnOnceTheySignOut() throws {
        let mine = entry(-60, drop: "drop-1")
        var app = try App([mine], owed: [mine])
        try app.press("sign-out")
        #expect(app.phone.settings["poopalz.account"] == nil)
        app.phone.signIn("sam")
        app.phone.keys["api-token"] = Data("made-up".utf8)
        let before = app.phone.asked.count
        try app.link("drop")
        #expect(app.asked.count == 1 && !app.phone.asked[before...].contains { $0.hasSuffix(list) }, "one at a time")
        try app.answer("200")
        #expect(app.asked.count == 2 && app.phone.settings[list] != nil)
    }

    private func entry(_ seconds: Double, drop: String?) -> GutLogEntry { GutLogEntry(type: .goodOl, at: now.addingTimeInterval(seconds), dropID: drop) }

    private static func phone(_ entries: [GutLogEntry], owed: [GutLogEntry]) -> FakePhone {
        var phone = FakePhone("sam", GutLog(entries: entries))
        phone.keys["api-token"] = Data("made-up".utf8)
        if !owed.isEmpty { phone.settings["poopalz.toMove.sam"] = .list(owed.map { .text($0.id.uuidString) }) }
        return phone
    }

    /// A tab that opens your log, or signs out.
    private struct Home: Page {
        var go: Go?
        mutating func hear(_ event: Event, now: Date) -> Job? {
            if event.id == "log", event.name == "press" { go = .open("log") }
            if event.id == "sign-out" { go = Leaving.go(.signOut) }
            return nil
        }
        mutating func takeGo() -> Go? {
            defer { go = nil }
            return go
        }
        func page(now: Date) -> Node { Node("Stack", "home") }
    }

    /// The app on a phone with Sam signed in, and our server, which only answers when the test says so.
    struct App {
        var phone: FakePhone
        /// What the server was asked, and what was said.
        private(set) var asked: [String] = [], said: [String] = []
        /// The phone's own back comes before the log's next save is answered.
        var backDuringSave = false
        /// The one of each method it hasn't answered.
        private var waiting: [String: String] = [:]
        private var brain = Brain { name, given, now in
            name == "frame" ? Frame(given: given, now: now) { _, _, _ in Home() } : Pages.open(name, given: given, now: now)
        }

        init(_ entries: [GutLogEntry], owed: [GutLogEntry], _ change: (inout FakePhone) -> Void = { _ in }) throws {
            phone = NewTimesTests.phone(entries, owed: owed)
            change(&phone)
            try tell(["type": "start", "link": "https://app.poopalz.com/drop"])
        }

        mutating func press(_ id: String) throws { try tell(["type": "event", "event": "press", "id": id]) }
        mutating func link(_ path: String) throws { try tell(["type": "device", "change": "link", "value": "https://app.poopalz.com/\(path)"]) }

        mutating func move(_ poo: GutLogEntry) throws {
            try press("log-\(poo.id.uuidString)")
            try press("how-move")
            try press("how-hour-back")
        }

        mutating func again() throws { try tell(["type": "device", "change": "network", "value": "online"]) }

        mutating func answer(_ said: String, to method: String = "PATCH") throws {
            let asked = waiting.removeValue(forKey: method), id = try #require(asked)
            let result: [String: Any] = Int(said).map { ["ok": true, "value": ["status": $0, "headers": [String: String](), "body": 0] as [String: Any]] } ?? ["ok": false, "error": said]
            try tell(["type": "answer", "id": id, "result": result], [Data("{}".utf8)])
        }

        private mutating func tell(_ message: [String: Any], _ bytes: [Data] = []) throws {
            let json = try JSONSerialization.data(withJSONObject: message.merging(["v": 2, "now": 1_800_000_000_000]) { $1 })
            let reply = try brain.reply(to: Packet(json: json, bytes: bytes))
            let read = try JSONDecoder().decode(Reply.self, from: reply.json)
            if let say = read.say { said.append(say) }
            for job in read.jobs ?? [] {
                let path = job.input["url"]?.text?.replacing("https://api.poopalz.com", with: "") ?? ""
                if path.hasPrefix("/v1/drops/"), let method = job.input["method"]?.text, ["PATCH", "DELETE"].contains(method) {
                    #expect(waiting[method] == nil, "one at a time")
                    if method == "PATCH" {
                        let body = try JSONDecoder().decode([String: String].self, from: reply.bytes[Int(try #require(job.input["body"]?.number))])
                        asked.append("\(path) \(body["at"]?.dropFirst(11).prefix(5) ?? "")")
                    } else {
                        asked.append("DELETE \(path)")
                    }
                    waiting[method] = job.id
                    continue
                }
                if backDuringSave, job.kind == "file-write" {
                    backDuringSave = false
                    try tell(["type": "device", "change": "back"])
                }
                let sent = job.input["bytes"]?.number.map { [reply.bytes[Int($0)]] } ?? []
                switch phone.answer(Job(id: job.id, work: .ask(kind: job.kind, input: .fields(job.input), bytes: sent))) ?? .failed("unsupported") {
                case .value(let value, let bytes):
                    let value = try JSONSerialization.jsonObject(with: JSONEncoder().encode(value), options: .fragmentsAllowed)
                    try tell(["type": "answer", "id": job.id, "result": ["ok": true, "value": value]], bytes)
                case .failed(let why): try tell(["type": "answer", "id": job.id, "result": ["ok": false, "error": why]])
                default: break
                }
            }
        }

        private struct Reply: Decodable {
            struct Asked: Decodable { var id: String, kind: String, input: [String: Value] }
            var jobs: [Asked]?, say: String?
        }
    }
}
