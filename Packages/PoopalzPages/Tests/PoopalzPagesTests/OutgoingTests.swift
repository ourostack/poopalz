import Foundation
#if canImport(PoopalzCore)
import PoopalzCore
#endif
import PoopalzRules
import Testing
@testable import PoopalzPages

/// What's sent from Drop: saved first, sent once, kept when it can't go, and said as it is.
@Suite struct OutgoingTests {
    private let mine = "outbox-riley.json", offline = "Will tell your pals when you're back online with Poopalz open."

    @Test func aPooIsSavedThenSentOnceAndSaysHowManyPalsItReached() throws {
        var phone = try Phone()
        phone.answers = [Phone.took(3)]
        try phone.press("drop-wheel", "send")
        let sent = try #require(phone.sent.first)
        try #require(phone.sent.count == 1 && sent["type"] == "goodOl" && sent["to"] == "all" && sent["line"] == .number(0) && sent["loo"] == "anyone" && sent["at"] == nil && sent["day"] == "2027-01-15")
        #expect(phone.savedAtSend == [[sent["clientId"]?.text ?? ""]], "it has to be in the file before it goes")
        #expect(phone.words.contains("Sent to 3 pals.") && phone.say == "Sent to 3 pals.")
        #expect(try phone.waiting(mine).isEmpty)
        try phone.press("back")
        try phone.foreground()
        try #require(phone.sent.count == 1 && !phone.words.contains { $0.contains("waiting") })
    }

    @Test func withNoSignalItWaitsAndGoesOnceWhenTheSignalIsBack() throws {
        var phone = try Phone()
        phone.hasSignal = false
        try phone.press("drop-wheel", "send")
        #expect(phone.words.contains(offline) && phone.say == offline)
        let key = try #require(phone.waiting(mine).first?.id)
        try phone.press("back")
        #expect(phone.words.contains("1 drop waiting to tell your pals"))
        phone.now += 60_000
        phone.hasSignal = true
        phone.answers = [Phone.took(2)]
        try phone.tell(["type": "device", "change": "network", "value": "online"])
        try #require(phone.sent.count == 1 && phone.sent[0]["clientId"] == .text(key) && phone.sent[0]["at"] == "2027-01-15T08:00:00.000Z" && phone.sent[0]["loo"] == nil)
        #expect(try phone.waiting(mine).isEmpty && !phone.words.contains { $0.contains("waiting") })
    }

    /// Shut, the page asks the phone's clock about the newest drop. That answer isn't the one the sending waits for.
    @Test func shuttingADuoWhileOneIsOnItsWayLosesNothing() throws {
        var phone = try Phone()
        phone.hasSignal = false
        try phone.press("drop-wheel", "send")
        try phone.press("back")
        phone.now += 60_000
        (phone.hasSignal, phone.isSlow) = (true, true)
        phone.feed = #"{"items":[{"id":"k1","type":"stanky","at":"2027-01-15T08:00:30.000Z","from":{"id":"kim","name":"Kim"},"mine":false,"reactions":[]}],"nextBefore":null}"#
        try phone.tell(["type": "device", "change": "network", "value": "online"])
        try #require(phone.sent.count == 1)
        try phone.tell(["type": "device", "change": "foldedShut", "value": true])
        try phone.end(Phone.took(2))
        #expect(try phone.sent.count == 1 && phone.waiting(mine).isEmpty)
    }

    @Test func itGoesWhenTheAppOpensNextOlderOnesFirst() throws {
        var phone = try Phone()
        phone.hasSignal = false
        try phone.press("drop-wheel", "send")
        try phone.press("back")
        phone.now += 5000
        try phone.press("drop-brewing")
        let keys = try phone.waiting(mine).map(\.id)
        #expect(keys.count == 2)
        phone.hasSignal = true
        phone.answers = [Phone.took(2), Phone.took(2)]
        try phone.start()
        #expect(phone.sent.map { $0["clientId"]?.text } == keys && phone.sent.map { $0["type"] } == ["goodOl", "warning"])
        #expect(try phone.waiting(mine).isEmpty)
    }

    @Test func aBusyServerIsTriedAgainInAWhile() throws {
        var phone = try Phone()
        phone.answers = [(503, "{}"), Phone.took(1)]
        try phone.press("drop-wheel", "send")
        try #require(phone.sent.count == 1 && phone.words.contains { $0.hasPrefix("Poopalz is busy") })
        #expect(phone.wakeAt == phone.now + 5000)
        phone.now += 5000
        try phone.tell(["type": "wake"])
        try #require(phone.sent.count == 2 && phone.sent[0]["clientId"] == phone.sent[1]["clientId"])
        #expect(phone.words.contains("Sent to 1 pal.") && phone.say == "Sent to 1 pal.")
    }

    @Test func oneTheServerRefusesIsNotKept() throws {
        var phone = try Phone()
        phone.answers = [(403, #"{"error":{"code":"not_pals","message":"You two aren't pals any more."}}"#)]
        try phone.press("drop-wheel", "send")
        #expect(phone.words.contains("Logged privately. You two aren't pals any more."))
        #expect(try phone.waiting(mine).isEmpty)
    }

    @Test func oneThatWaitedADaySaysYourPalsWereNotTold() throws {
        var phone = try Phone()
        phone.hasSignal = false
        try phone.press("drop-wheel", "send")
        try phone.press("back")
        phone.now += 86_400_000
        try phone.tell(["type": "device", "change": "network", "value": "online"])
        #expect(phone.words.contains("One poo waited a day to send, so your pals weren't told. It's still in your log."))
        #expect(try phone.waiting(mine).isEmpty)
    }

    /// With your own words, and only for the pals you picked.
    @Test func picksAndYourOwnWordsGoWithIt() throws {
        var phone = try Phone()
        try phone.press("drop-choose")
        try phone.press("drop-pal-kim")
        try phone.press("drop-write")
        try phone.tell(["type": "event", "event": "change", "id": "drop-own", "value": ["text": "Clear the hall", "edit": 1]])
        phone.answers = [Phone.took(1)]
        try phone.press("drop-wheel", "send")
        #expect(phone.sent.first?["to"] == .list(["kim"]) && phone.sent.first?["words"] == "Clear the hall" && phone.sent.first?["line"] == nil)
    }

    // MARK: A 🚨 and what it became

    @Test func aLandingTellsTheServerWhichWarningItWas() throws {
        var phone = try Phone()
        phone.answers = [Phone.took(2, id: "w1"), Phone.took(1)]
        try phone.press("drop-brewing")
        phone.now += 60_000
        try phone.land("coffee")
        try #require(phone.sent.count == 2 && phone.sent[1]["brewed"] == "w1" && phone.sent[1]["to"] == .list([]) && phone.sent[1]["type"] == "coffee")
        #expect(phone.sent[1]["clientId"] != phone.sent[0]["clientId"] && phone.sent[1]["at"] == "2027-01-15T08:00:00.000Z")
        #expect(phone.words.contains("Your pals can see how it ended."))
    }

    @Test func aWarningThatWaitsAndItsLandingAreOne() throws {
        var phone = try Phone()
        phone.hasSignal = false
        try phone.press("drop-brewing")
        let key = try phone.waiting(mine).first?.id
        phone.now += 60_000
        try phone.land("coffee")
        let left = try phone.waiting(mine)
        #expect(left.count == 1 && left[0].id == key && left[0].type == .coffee && left[0].audience == .all)
    }

    /// The 🚨 is on its way when it lands. `reaches` is whether the server takes it.
    @Test(arguments: [true, false]) func landingWhileTheWarningIsOnItsWayMakesOnePoo(reaches: Bool) throws {
        var phone = try Phone()
        phone.isSlow = true
        try phone.press("drop-brewing")
        phone.now += 60_000
        try phone.land("coffee")
        let saved = try phone.waiting(mine)
        try #require(phone.sent.count == 1 && saved.count == 1 && saved[0].type == .coffee && saved[0].id == phone.sent[0]["clientId"]?.text)
        phone.isSlow = false
        phone.answers = [Phone.took(1)]
        try phone.end(reaches ? Phone.took(2, id: "w1") : nil)
        if reaches {
            try #require(phone.sent.count == 2 && phone.sent[1]["brewed"] == "w1" && phone.sent[1]["to"] == .list([]) && phone.sent[1]["clientId"] != phone.sent[0]["clientId"])
            #expect(try phone.waiting(mine).isEmpty)
        } else {
            #expect(try phone.sent.count == 1 && phone.waiting(mine).map(\.id) == saved.map(\.id))
        }
    }

    /// A day on, our server leaves the 🚨 as it was.
    @Test func aLandingThatCameTooLateIsNotCalledOne() throws {
        var phone = try Phone()
        phone.answers = [Phone.took(2, id: "w1", type: "warning"), Phone.took(2, id: "w1", type: "warning")]
        try phone.press("drop-brewing")
        phone.now += 90_000_000
        try phone.land("coffee")
        #expect(phone.sent.count == 2 && phone.say == "Logged privately.")
    }

    // MARK: Who and where

    /// Our server not knowing them signs them out, and what they sent is there when they're back.
    @Test func signedOutItWaitsForANewSignInAndUsesThat() throws {
        var phone = try Phone()
        phone.iOSSends = true
        phone.answers = [(401, "{}")]
        try phone.press("drop-wheel", "send")
        #expect(phone.say == "Logged. Will tell your pals once you've signed in again.")
        #expect(phone.settings["poopalz.account"] == nil && phone.token == nil && phone.handed.last?["items"] == .list([]))
        let key = try #require(phone.waiting(mine).first?.id)
        phone.signIn("n3w")
        phone.answers = [Phone.took(3)]
        try phone.start()
        #expect(try phone.sent.count == 2 && phone.sent[1]["clientId"] == .text(key) && phone.waiting(mine).isEmpty)
    }

    /// It was about the token they had before.
    @Test func aLateRefusalDoesNotEndANewerSignIn() throws {
        var phone = try Phone()
        phone.isSlow = true
        try phone.press("drop-wheel", "send")
        phone.isSlow = false
        phone.signIn("n3w")
        try phone.foreground()
        try phone.end((401, "{}"))
        #expect(phone.settings["poopalz.account"] != nil && phone.token == "n3w")
        #expect(try phone.waiting(mine).count == 1)
    }

    /// A new phone has the account from the old one's backup, and no token.
    @Test func onePressedBeforeThePhoneFoundNoTokenIsSavedBeforeLeaving() throws {
        var phone = try Phone(start: false)
        (phone.token, phone.isSilent) = (nil, true)
        try phone.start()
        try phone.press("drop-wheel", "send")
        phone.isSilent = false
        try phone.catchUp()
        #expect(try phone.settings["poopalz.account"] == nil && phone.waiting(mine).count == 1 && phone.sent.isEmpty)
    }

    @Test func whenThePhoneCannotSayWhoYouAreItKeepsItAndSendsItOnceItCan() throws {
        var phone = try Phone(locked: ["poopalz.account"])
        try phone.press("drop-wheel", "send")
        #expect(phone.sent.isEmpty && phone.words.contains { $0.hasPrefix("Will tell your pals soon.") })
        let key = try #require(phone.waiting("outbox.json").first?.id)
        phone.locked = []
        phone.answers = [Phone.took(2)]
        try phone.foreground()
        #expect(phone.sent.map { $0["clientId"] } == [.text(key)] && phone.files["outbox.json"] == nil)
        #expect(try phone.waiting(mine).isEmpty)
    }

    @Test func nothingIsSavedOverAFileThatCannotBeRead() throws {
        var phone = try Phone()
        phone.hasSignal = false
        try phone.press("drop-wheel", "send")
        let old = try phone.waiting(mine).map(\.id)
        phone.locked = [mine]
        try phone.start()
        try phone.press("drop-wheel", "send")
        #expect(try phone.waiting(mine).map(\.id) == old)
        #expect(phone.words.contains { $0.hasPrefix("Your pals haven't heard yet") })
        phone.locked = []
        try phone.foreground()
        #expect(try phone.waiting(mine).count == 2 && phone.waiting(mine).first?.id == old[0])
    }

    @Test func oneSentBeforeThePhoneSaidWhoYouAreIsStillYours() throws {
        var phone = try Phone(start: false)
        phone.isSilent = true
        try phone.start()
        try phone.press("drop-wheel", "send")
        #expect(phone.sent.isEmpty)
        phone.isSilent = false
        phone.answers = [Phone.took(2)]
        try phone.catchUp()
        try #require(phone.sent.count == 1 && phone.words.contains("Sent to 2 pals."))
    }

    @Test func nobodyMadeUpSendsAnything() throws {
        var phone = try Phone(start: false)
        phone.settings = [:]
        try phone.start()
        try phone.press("drop-wheel", "send")
        #expect(phone.sent.isEmpty && phone.files.isEmpty && phone.words.contains("Sent to 2 pals."))
        try phone.start("drop?signal=none")
        try phone.press("drop-wheel", "send")
        #expect(phone.sent.isEmpty && phone.files.isEmpty && phone.words.contains(offline))
        try phone.press("back")
        #expect(phone.words.contains("1 drop waiting to tell your pals"))
    }

    // MARK: iOS

    @Test func whatIOSSentIsCrossedOffButNotWhatItBecame() throws {
        var phone = try Phone(start: false)
        (phone.hasSignal, phone.iOSSends) = (false, true)
        try phone.start()
        try phone.press("drop-brewing")
        #expect(phone.words.contains("Will tell your pals when you're back online. Just don't swipe Poopalz away."))
        let warning = try #require(phone.handed.last?["items"]?.list?.first)
        try phone.land("coffee")
        func errand(_ drop: Value) throws {
            let value = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Value.fields(["sentAsleep": .fields(["drop": drop, "answer": .fields(["id": "d1", "type": "coffee", "at": "2027-01-15T08:00:00.000Z", "recipientCount": .number(2)])])])))
            try phone.tell(["type": "errand", "id": "e1", "value": value])
        }
        try errand(warning)
        #expect(try phone.waiting(mine).count == 1 && phone.errandsDone == ["e1"])
        try errand(try #require(phone.handed.last?["items"]?.list?.first))
        #expect(try phone.waiting(mine).isEmpty && phone.handed.last?["items"] == .list([]) && phone.sent.isEmpty)
    }

    // MARK: Deleted from your log

    /// This page has its own copy of what waits.
    @Test func aPooDeletedFromYourLogIsNeverSent() throws {
        let poo = GutLogEntry(type: .gassy, at: Date(timeIntervalSince1970: 1_799_999_000)), log = "gut-log.json"
        func waits(_ entry: UUID) -> OutboxDrop { OutboxDrop(type: .gassy, audience: .all, at: poo.at, logEntry: entry) }
        let gone = waits(poo.id), other = waits(UUID())
        var phone = try Phone(start: false)
        phone.hasSignal = false
        phone.files[log] = try JSONEncoder.poopalz.encode(GutLog(entries: [poo]))
        phone.files[mine] = try JSONEncoder.poopalz.encode(Outbox(items: [gone, other]))
        for key in ["poopalz.logOwner", "poopalz.lastHere"] { phone.settings[key] = "riley" }
        try phone.start()
        for id in ["frame-me", "me-log", "log-\(poo.id.uuidString)", "how-delete", "how-delete-yes"] { try phone.press(id) }
        try #require(phone.say == "Deleted from your log.")
        phone.hasSignal = true
        phone.answers = [Phone.took(1)]
        phone.now += 60_000
        try phone.tell(["type": "device", "change": "network", "value": "online"])
        #expect(phone.sent.map { $0["clientId"] } == [.text(other.id)] && phone.deleted == [gone.id])
        #expect(try phone.waiting(mine).isEmpty)
    }

    @Test func norIsOneThatWasStillBeingReadFromTheFile() throws {
        let gone = OutboxDrop(type: .gassy, audience: .all, at: Date(timeIntervalSince1970: 1_799_999_000), logEntry: UUID())
        var phone = try Phone(start: false)
        phone.files[mine] = try JSONEncoder.poopalz.encode(Outbox(items: [gone]))
        phone.beforeRead = { try $0.tell(["type": "event", "event": "news", "id": "how", "value": ["deleted": [gone.id]]]) }
        try phone.start()
        #expect(phone.beforeRead == nil && phone.sent.isEmpty)
    }

    // MARK: Today's app

    #if canImport(PoopalzCore)
    @Test func todaysAppOpensWhatThePageSavedAndThePageWhatTheAppSaved() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = OutboxFile(url: folder.appendingPathComponent("outbox.json")).shelf(for: "riley")
        let before = OutboxDrop(type: .gassy, audience: .pals(["kim"]), at: Date(timeIntervalSince1970: 1_799_999_000), logEntry: UUID(), says: Says(words: "Oh no"))
        try file.save(Outbox(items: [before]))
        var phone = try Phone(start: false)
        phone.hasSignal = false
        phone.files[mine] = try Data(contentsOf: file.url)
        try phone.start()
        try phone.press("drop-wheel", "send")
        try #require(phone.files[mine]).write(to: file.url)
        let items = file.load().items
        try #require(items.count == 2)
        #expect(items[0].id == before.id && items[0].logEntry == before.logEntry && items[0].says == before.says && items[0].audience == before.audience)
        #expect(items[1].type == .goodOl && items[1].audience == .all && items[1].at == Date(timeIntervalSince1970: 1_800_000_000) && items[1].says == Says(line: 0))
    }
    #endif
}

/// A phone somebody is signed in on, with files, settings, keys and a server.
private struct Phone {
    typealias Answer = (status: Int, body: String)

    var now = 1_800_000_000_000
    var files: [String: Data] = [:], settings: [String: Any] = [:]
    /// Names of files and settings it can't read now.
    var locked: Set<String> = []
    var token: String? = "t0ken"
    var hasSignal = true, iOSSends = false
    /// The server takes its time over a poo, until `end`. A silent phone answers nothing until `catchUp`.
    var isSlow = false, isSilent = false
    var answers: [Answer] = []
    /// Comes once, while what waits is being read.
    var beforeRead: ((inout Phone) throws -> Void)?
    private(set) var deleted: [String] = []
    var feed = #"{"items":[]}"#
    private(set) var sent: [[String: Value]] = [], handed: [Value] = [], savedAtSend: [[String]] = []
    private(set) var say: String?, wakeAt: Int?, errandsDone: [String] = [], words: [String] = []
    private var brain = Brain(), slow: String?, unanswered: [(job: [String: Any], bytes: [Data])] = []

    init(locked: Set<String> = [], start: Bool = true) throws {
        self.locked = locked
        signIn("t0ken")
        if start { try self.start() }
    }

    mutating func signIn(_ token: String) {
        let account = #"{"findable":false,"handle":"riley","id":"riley","inviteCode":"abc","name":"Riley","signIns":["apple"]}"#
        settings["poopalz.account"] = ["$bytes": Data(account.utf8).base64EncodedString()]
        self.token = token
    }

    static func took(_ count: Int, id: String = "d1", type: String = "goodOl") -> Answer { (201, #"{"drop":{"id":"\#(id)","type":"\#(type)","at":"2027-01-15T08:00:00.000Z","recipientCount":\#(count)}}"#) }

    func waiting(_ file: String) throws -> [OutboxDrop] { try files[file].map { try JSONDecoder.poopalz.decode(Outbox.self, from: $0).items } ?? [] }

    mutating func start(_ path: String = "drop") throws {
        brain = Brain()
        try tell(["type": "start", "link": "https://app.poopalz.com/\(path)"])
    }

    mutating func foreground() throws { try tell(["type": "life", "state": "foreground"]) }
    mutating func press(_ id: String, _ event: String = "press") throws { try tell(["type": "event", "event": event, "id": id]) }

    /// "It's happening!", and which it was.
    mutating func land(_ kind: String) throws {
        now += 2000
        try press("loo-landing")
        let id = try #require(wheel, "no wheel to pick from")
        try tell(["type": "event", "event": "pick", "id": id, "value": ["option": kind]])
        try press(id, "send")
    }

    mutating func end(_ answer: Answer?) throws {
        let id = try #require(slow)
        slow = nil
        try tell(["type": "answer", "id": id, "result": Self.result(answer)], bytes: [Data((answer?.body ?? "").utf8)])
    }

    mutating func catchUp() throws {
        let all = unanswered
        unanswered = []
        for one in all { try answer(one.job, one.bytes) }
    }

    private var wheel: String?

    mutating func tell(_ message: [String: Any], bytes: [Data] = []) throws {
        let json = try JSONSerialization.data(withJSONObject: message.merging(["v": 2, "now": now]) { $1 })
        let reply = try brain.reply(to: Packet(json: json, bytes: bytes))
        let said = try #require(try JSONSerialization.jsonObject(with: reply.json) as? [String: Any])
        func all(_ node: [String: Any]) -> [[String: Any]] { [node] + (node["children"] as? [[String: Any]] ?? []).flatMap(all) }
        let nodes = all(try #require(said["tree"] as? [String: Any]))
        words = nodes.compactMap { ($0["props"] as? [String: Any])?["text"] as? String }
        wheel = nodes.last { $0["component"] as? String == "App.Wheel" }?["id"] as? String
        if let now = said["say"] as? String { say = now }
        wakeAt = said["wakeAt"] as? Int
        errandsDone += said["errandsDone"] as? [String] ?? []
        for job in said["jobs"] as? [[String: Any]] ?? [] {
            if isSilent { unanswered.append((job, reply.bytes)) } else { try answer(job, reply.bytes) }
        }
    }

    private static func result(_ answer: Answer?) -> [String: Any] {
        guard let answer else { return ["ok": false, "error": "offline"] }
        return ["ok": true, "value": ["status": answer.status, "headers": [:] as [String: String], "body": 0] as [String: Any]]
    }

    private mutating func answer(_ job: [String: Any], _ given: [Data]) throws {
        let id = try #require(job["id"] as? String), kind = try #require(job["kind"] as? String), input = try #require(job["input"] as? [String: Any])
        let name = (input["path"] ?? input["key"]) as? String ?? ""
        var result: [String: Any] = ["ok": true, "value": NSNull()], bytes: [Data] = []
        switch kind {
        case _ where locked.contains(name): result = ["ok": false, "error": "locked"]
        case "file-read" where name == "outbox-riley.json" && beforeRead != nil:
            let now = beforeRead
            beforeRead = nil
            let file = files[name]
            try now?(&self)
            if let file { (result["value"], bytes) = (0, [file]) }
        case "file-read": if let file = files[name] { (result["value"], bytes) = (0, [file]) } else { result = ["ok": false, "error": "missing"] }
        case "file-write": files[name] = given[try #require(input["bytes"] as? Int)]
        case "file-delete": files[name] = nil
        case "setting-read": if let value = settings[name] { result["value"] = value } else { result = ["ok": false, "error": "missing"] }
        case "setting-write": settings[name] = input["value"]
        case "setting-delete": settings[name] = nil
        case "key-read": if let token { (result["value"], bytes) = (0, [Data(token.utf8)]) } else { result = ["ok": false, "error": "missing"] }
        case "key-delete": token = nil
        case "App.SendAsleep" where iOSSends: handed.append(try JSONDecoder().decode(Value.self, from: JSONSerialization.data(withJSONObject: input)))
        case "request" where input["method"] as? String == "DELETE":
            if hasSignal { deleted.append((input["url"] as? String ?? "").replacing("https://api.poopalz.com/v1/drops/", with: "")) }
            (result, bytes) = (Self.result(hasSignal ? (200, "{}") : nil), [Data("{}".utf8)])
        case "request":
            let isPals = (input["url"] as? String)?.hasSuffix("/v1/pals") == true, isFeed = (input["url"] as? String)?.contains("/v1/feed?") == true, isWhether = (input["url"] as? String)?.contains("/v1/accounts/") == true
            if !isPals, !isFeed, !isWhether, hasSignal {
                #expect(input["url"] as? String == "https://api.poopalz.com/v1/drops" && input["method"] as? String == "POST" && (input["headers"] as? [String: String])?["authorization"] == "Bearer \(token ?? "")")
                sent.append(try JSONDecoder().decode([String: Value].self, from: given[try #require(input["body"] as? Int)]))
                savedAtSend.append(try (waiting("outbox-riley.json")).map(\.id))
                if isSlow { slow = id; return }
            }
            let answer: Answer? = !hasSignal ? nil : isPals ? (200, #"{"pals":[{"id":"kim","name":"Kim"},{"id":"lee","name":"Lee"}]}"#) : isFeed ? (200, feed) : isWhether ? (200, #"{"exists":true}"#) : answers.isEmpty ? nil : answers.removeFirst()
            (result, bytes) = (Self.result(answer), [Data((answer?.body ?? "").utf8)])
        default: result = ["ok": false, "error": "unsupported"]
        }
        try tell(["type": "answer", "id": id, "result": result], bytes: bytes)
    }
}
