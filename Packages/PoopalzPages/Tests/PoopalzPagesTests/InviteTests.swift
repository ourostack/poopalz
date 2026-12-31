import Foundation
import Testing
@testable import PoopalzPages

/// Made-up people, and a device that keeps what it's asked to and answers what a server would.
@Suite struct InviteTests {
    static let link = "https://poopalz.com/p/K7QP2XWM"

    @Test func signedInAYesMakesYouPals() throws {
        var phone = Phone(keys: ["api-token": "made-up"])
        try phone.start(link: Self.link)
        #expect(phone.words.contains("Maya (@maya) sent you their link. You'll each know when the other one goes."))
        #expect(phone.asked == ["GET /v1/invites/k7qp2xwm made-up"])
        #expect(phone.settings["pending-invite"] == .maya)
        try phone.press("invite-yes")
        #expect(phone.asked.last == "POST /v1/pals made-up")
        #expect(phone.words.contains("Maya is your pal now 🙌"))
        #expect(phone.settings["pending-invite"] == .nobody)
        try phone.press("back")
        #expect(phone.tree == "toilet")
    }

    @Test func somebodyNewIsAskedOnceAndIsTheirPalOnceSignedIn() throws {
        var phone = Phone()
        try phone.start(link: Self.link)
        #expect(phone.words.contains("Maya (@maya) wants to be your pal. You'll each know when the other one goes."))
        #expect(phone.asked == ["GET /v1/invites/k7qp2xwm?signedOut=1 nobody"])
        try phone.press("invite-yes")
        #expect(phone.tree == "signin")
        // Coming back from the email or the text by the same link loses nothing.
        try phone.open(Self.link)
        #expect(phone.tree == "signin")
        try phone.signIn()
        #expect(phone.asked.last == "POST /v1/pals fresh")
        #expect(phone.words.contains("Maya is your pal now 🙌"))
        #expect(phone.keys["api-token"] == "fresh" && phone.settings["account-id"] == .text("sam"))
    }

    @Test func anInviteIsStillThereAfterTheAppWasClosedHalfway() throws {
        var phone = Phone()
        try phone.start(link: Self.link)
        try phone.press("invite-yes")
        try phone.start()
        #expect(phone.words.contains("Say hi to Maya"))
        try phone.press("back")
        #expect(phone.settings["pending-invite"] == .nobody)
        try phone.start()
        #expect(phone.tree == "toilet")
    }

    @Test func signingInLastsAndADeviceThatCantKeepItLetsYouInAnyway() throws {
        var phone = Phone()
        try phone.start(link: "https://app.poopalz.com/signin")
        try phone.signIn()
        #expect(phone.tree == "toilet")
        try phone.start(link: Self.link)
        #expect(phone.asked.last == "GET /v1/invites/k7qp2xwm fresh")

        var browser = Phone(keepsNothing: true)
        try browser.start(link: Self.link)
        try browser.press("invite-yes")
        try browser.signIn()
        #expect(browser.words.contains("Maya is your pal now 🙌"))
    }

    @Test(arguments: ["https://poopalz.com/p/gone4ever", "https://poopalz.com/p/%F0%9F%92%A9"], [false, true])
    func aDeadInviteSaysSoUntilItsClosed(link: String, startsTheApp: Bool) throws {
        let dead = "This invite has gone down the drain"
        // An older invite goes with it.
        var phone = Phone(keys: ["api-token": "made-up"], settings: ["pending-invite": .maya])
        try phone.start(link: startsTheApp ? link : nil)
        if !startsTheApp { try phone.open(link) }
        #expect(phone.words.contains(dead))
        try phone.start()
        #expect(phone.words.contains(dead))
        try phone.press("back")
        try phone.start()
        #expect(phone.tree == "toilet")
    }

    @Test(arguments: [false, true]) func aYesHearsHowItWentAlsoWhenTheyGoBack(offline: Bool) throws {
        var phone = Phone(keys: ["api-token": "made-up"])
        try phone.start(link: Self.link)
        phone.isSlow = true
        try phone.press("invite-yes")
        try phone.tell(["type": "device", "change": "back"])
        phone.offline = offline
        try phone.catchUp()
        #expect(phone.words.contains(offline ? "Can't reach Poopalz right now. Try again in a moment." : "Maya is your pal now 🙌"))
        #expect(phone.settings["pending-invite"] == (offline ? .maya : .nobody))
    }

    @Test func anotherLinkLeavesTheInviteWaiting() throws {
        var phone = Phone()
        try phone.start(link: Self.link)
        try phone.open("https://app.poopalz.com/signin")
        #expect(phone.tree == "signin")
        try phone.signIn()
        #expect(phone.words.contains("Add pal"))
        try phone.open("https://app.poopalz.com/toilet")
        #expect(phone.tree == "toilet" && phone.settings["pending-invite"] == .maya)
        try phone.press("back")
        #expect(phone.words.contains("Add pal"))

        var closed = Phone(settings: ["pending-invite": .maya])
        try closed.start(link: "https://app.poopalz.com/signin")
        #expect(closed.tree == "signin")
        try closed.signIn()
        #expect(closed.words.contains("Add pal"))
    }

    @Test func aNewerInviteKeepsASignInThatsUnderWay() throws {
        var phone = Phone()
        try phone.start(link: Self.link)
        try phone.press("invite-yes")
        try phone.askForCode()
        try phone.open("https://poopalz.com/p/another1")
        #expect(phone.words.contains("Say hi to Maya"))
        try phone.press("invite-yes")
        #expect(phone.ids.contains("signin-code"))
        try phone.type("123456", in: "signin-code")
        #expect(phone.asked.last == "POST /v1/pals fresh" && phone.codes == ["another1"])
    }

    /// `ended` is how the first try to add Maya goes, after something else opened over it.
    @Test(arguments: ["https://app.poopalz.com/toilet", "https://poopalz.com/p/another1", "https://poopalz.com/p/%F0%9F%92%A9"], [false, true])
    func aYesHearsHowItWentWhateverOpensMeanwhile(link: String, offline: Bool) throws {
        var phone = Phone(keys: ["api-token": "made-up"])
        try phone.start(link: Self.link)
        phone.isSlow = true
        try phone.press("invite-yes")
        phone.offline = offline
        try phone.answerNext()
        phone.offline = false
        try phone.tell(["type": "device", "change": "link", "value": link])
        try phone.catchUp()
        if !link.contains("toilet") {
            #expect(phone.words.contains(link.contains("another1") ? "Add pal" : "This invite has gone down the drain"))
            try phone.press("back")
        } else if offline { try phone.press("back") }
        if offline { try phone.press("invite-again") }
        #expect(phone.words.contains("Maya is your pal now 🙌") || !offline && link.contains("toilet"))
        #expect(phone.codes == ["k7qp2xwm"])
    }

    @Test func howItWentComesOverAPageOpenedMeanwhile() throws {
        var phone = Phone(keys: ["api-token": "made-up"])
        try phone.start(link: Self.link)
        phone.isSlow = true
        try phone.press("invite-yes")
        try phone.open("https://app.poopalz.com/toilet")
        #expect(phone.tree == "toilet")
        try phone.catchUp()
        #expect(phone.words.contains("Maya is your pal now 🙌"))
        try phone.start()
        #expect(phone.tree == "toilet")
    }

    /// The network's news can come before the request that was cut off ends.
    @Test(arguments: [false, true]) func theNetworkMayComeBackFirst(saysYes: Bool) throws {
        var phone = Phone(keys: ["api-token": "made-up"])
        try phone.start(link: saysYes ? Self.link : nil)
        phone.isSlow = true
        if saysYes { try phone.press("invite-yes") } else { try phone.open(Self.link) }
        try phone.tell(["type": "device", "change": "network", "value": "online"])
        phone.offline = true
        try phone.answerNext()
        phone.offline = false
        try phone.catchUp()
        #expect(phone.words.contains(saysYes ? "Maya is your pal now 🙌" : "Add pal"))
    }

    @Test(arguments: ["cancelled", "timed-out", "locked"]) func aSaveThatWasStoppedIsMadeLater(why: String) throws {
        var phone = Phone()
        try phone.start(link: "https://app.poopalz.com/signin")
        phone.cannotKeep = why
        try phone.tell(["type": "life", "state": "background"])
        try phone.signIn()
        phone.cannotKeep = nil
        try phone.tell(["type": "life", "state": "foreground"])
        try phone.start(link: Self.link)
        #expect(phone.asked.last == "GET /v1/invites/k7qp2xwm fresh")
    }

    @Test(arguments: [false, true], ["cancelled", "timed-out", "locked"]) func aPhoneThatCantLookYetIsReadLater(savedInvite: Bool, why: String) throws {
        var phone = Phone(keys: ["api-token": "made-up"], settings: savedInvite ? ["pending-invite": .maya] : [:])
        phone.cannotKeep = why
        try phone.start(link: savedInvite ? nil : Self.link, inTheBack: true)
        #expect(!phone.asked.contains { $0.contains("signedOut") })
        phone.cannotKeep = nil
        try phone.tell(["type": "life", "state": "foreground"])
        #expect(phone.words.contains("Add pal"))
        #expect(phone.settings["pending-invite"] == .maya)
        try phone.press("invite-yes")
        #expect(phone.asked.last == "POST /v1/pals made-up")
    }

    @Test func offlineItKeepsTheInviteAndTriesAgain() throws {
        var phone = Phone(keys: ["api-token": "made-up"], offline: true)
        try phone.start(link: Self.link)
        #expect(phone.words.contains("Can't reach Poopalz right now. Try again in a moment."))
        phone.offline = false
        try phone.press("invite-again")
        phone.offline = true
        try phone.press("invite-yes")
        #expect(phone.settings["pending-invite"] == .maya)
        phone.offline = false
        try phone.press("invite-again")
        #expect(phone.words.contains("Maya is your pal now 🙌"))
    }

    @Test func theAnswerComesWhenTheNetworkDoes() throws {
        let online = ["type": "device", "change": "network", "value": "online"]
        var phone = Phone(keys: ["api-token": "made-up"], offline: true)
        try phone.start(link: Self.link)
        phone.offline = false
        try phone.tell(online)
        #expect(phone.words.contains("Add pal"))
        phone.offline = true
        try phone.press("invite-yes")
        phone.offline = false
        try phone.tell(online)
        #expect(phone.words.contains("Maya is your pal now 🙌"))

        var no = Phone(offline: true)
        try no.start(link: Self.link)
        try no.press("back")
        no.offline = false
        let asked = no.asked
        try no.tell(online)
        #expect(no.asked == asked && no.tree == "toilet")
    }

    @Test func aSignInTheServerForgotIsAskedForAgain() throws {
        var phone = Phone(keys: ["api-token": "stale"])
        try phone.start(link: Self.link)
        try phone.press("invite-yes")
        #expect(phone.asked.last == "POST /v1/pals stale" && phone.words.contains("Say hi to Maya"))
        try phone.press("invite-yes")
        try phone.signIn()
        #expect(phone.words.contains("Maya is your pal now 🙌"))
    }

    @Test func yourOwnLinkAddsNobodyAndLeavesAWaitingInvite() throws {
        let own = "https://poopalz.com/p/myowncode"
        var phone = Phone(keys: ["api-token": "made-up"], settings: ["pending-invite": .maya])
        try phone.start(link: own)
        #expect(phone.words.contains("That's your own link") && !phone.words.contains("Add pal"))
        #expect(phone.settings["pending-invite"] == .maya)
        try phone.press("back")
        #expect(phone.words.contains("Add pal"))

        // Also when the phone was locked as it opened, so nobody could tell whose it is yet.
        var locked = Phone(keys: ["api-token": "made-up"], settings: ["pending-invite": .maya])
        locked.cannotKeep = "locked"
        try locked.start(link: own)
        locked.cannotKeep = nil
        try locked.tell(["type": "life", "state": "foreground"])
        #expect(locked.words.contains("That's your own link"))
        try locked.press("back")
        #expect(locked.words.contains("Add pal") && locked.settings["pending-invite"] == .maya)

        // Nobody can tell whose it is before they sign in.
        var new = Phone()
        try new.start(link: own)
        try new.press("invite-yes")
        try new.signIn()
        #expect(new.words.contains("That's your own link") && new.codes.isEmpty)
    }

    @Test func anInviteThatWaitedInTheInboxOpensAndIsDone() throws {
        var phone = Phone(keys: ["api-token": "made-up"])
        try phone.start()
        try phone.tell(["type": "errand", "id": "e1", "value": ["link": Self.link]])
        #expect(phone.done == ["e1"])
        #expect(phone.words.contains("Add pal"))
    }

    @Test func aNewerInviteTakesThePlaceOfAnOlderOne() throws {
        var phone = Phone(keys: ["api-token": "made-up"])
        try phone.start(link: Self.link)
        try phone.open("https://poopalz.com/p/another1")
        #expect(phone.asked.last == "GET /v1/invites/another1 made-up")
        #expect(phone.settings["pending-invite"] == .list([.fields(["code": "another1"])]))
        try phone.press("back")
        #expect(phone.tree == "toilet")
    }
}

private extension Value {
    static let maya = Value.list([.fields(["code": "k7qp2xwm"])])
    static let nobody = Value.list([])
}

/// Does each job in the order it was asked, as a phone would, until nothing is left.
private struct Phone {
    var keys: [String: String] = [:]
    var settings: [String: Value] = [:]
    var keepsNothing = false
    var offline = false
    /// Why it can't read or save anything just now.
    var cannotKeep: String?
    /// Leaves what's asked for until `catchUp`.
    var isSlow = false

    /// Each request, with who asked.
    var asked: [String] = []
    /// The invites it said yes to.
    var codes: [String] = []
    var done: [String] = []
    var node: [String: Any] = [:]
    private var brain = Brain()
    private var edits = 0
    private var left: [(job: [String: Any], bytes: [Data])] = []

    init(keys: [String: String] = [:], settings: [String: Value] = [:], keepsNothing: Bool = false, offline: Bool = false) {
        (self.keys, self.settings, self.keepsNothing, self.offline) = (keys, settings, keepsNothing, offline)
    }

    mutating func start(link: String? = nil, inTheBack: Bool = false) throws {
        brain = Brain()
        left = []
        try hear(["type": "start"].merging(link.map { ["link": $0] } ?? [:]) { $1 })
        if inTheBack { try hear(["type": "life", "state": "background"]) }
        try catchUp()
    }

    mutating func open(_ link: String) throws { try tell(["type": "device", "change": "link", "value": link]) }
    mutating func press(_ id: String) throws { try tell(["type": "event", "event": "press", "id": id]) }

    mutating func type(_ text: String, in id: String) throws {
        edits += 1
        try tell(["type": "event", "event": "change", "id": id, "value": ["text": text, "edit": edits]])
    }

    mutating func askForCode() throws {
        try type("sam@example.com", in: "signin-address")
        try press("signin-send")
    }

    mutating func signIn() throws {
        try askForCode()
        try type("123456", in: "signin-code")
    }

    mutating func tell(_ message: [String: Any]) throws {
        try hear(message)
        if !isSlow { try catchUp() }
    }

    mutating func catchUp() throws {
        isSlow = false
        while !left.isEmpty { try answerNext() }
    }

    mutating func answerNext() throws {
        let (job, bytes) = left.removeFirst()
        let id = try #require(job["id"] as? String), kind = try #require(job["kind"] as? String), input = try #require(job["input"] as? [String: Any])
        let (result, given) = try answer(kind, input, bytes)
        try hear(["type": "answer", "id": id, "result": result], given)
    }

    private mutating func hear(_ message: [String: Any], _ bytes: [Data] = []) throws {
        let json = try JSONSerialization.data(withJSONObject: message.merging(["v": 2, "now": 1_800_000_000_000]) { $1 })
        let reply = try brain.reply(to: Packet(json: json, bytes: bytes))
        let said = try #require(try JSONSerialization.jsonObject(with: reply.json) as? [String: Any])
        node = try #require(said["tree"] as? [String: Any])
        done += said["errandsDone"] as? [String] ?? []
        left += (said["jobs"] as? [[String: Any]] ?? []).map { ($0, reply.bytes) }
    }

    private mutating func answer(_ kind: String, _ input: [String: Any], _ bytes: [Data]) throws -> ([String: Any], [Data]) {
        func no(_ why: String) -> ([String: Any], [Data]) { (["ok": false, "error": why], []) }
        func yes(_ value: Any, _ bytes: [Data] = []) -> ([String: Any], [Data]) { (["ok": true, "value": value], bytes) }
        if keepsNothing, kind.hasPrefix("key-") || kind.hasPrefix("setting-") { return no("unsupported") }
        if let cannotKeep, kind.hasPrefix("key-") || kind.hasPrefix("setting-") { return no(cannotKeep) }
        let key = input["key"] as? String ?? ""
        switch kind {
        case "key-read": return keys[key].map { yes(0, [Data($0.utf8)]) } ?? no("missing")
        case "key-write":
            keys[key] = String(decoding: bytes[try #require(input["bytes"] as? Int)], as: UTF8.self)
            return yes(NSNull())
        case "setting-read":
            guard let value = settings[key] else { return no("missing") }
            return yes(try JSONSerialization.jsonObject(with: JSONEncoder().encode(value), options: .fragmentsAllowed))
        case "setting-write":
            settings[key] = try JSONDecoder().decode(Value.self, from: JSONSerialization.data(withJSONObject: try #require(input["value"]), options: .fragmentsAllowed))
            return yes(NSNull())
        case "random": return yes(0, [Data(count: 32)])
        case "request":
            let body = try (input["body"] as? Int).map { try JSONDecoder().decode([String: String].self, from: bytes[$0]) } ?? [:]
            let who = ((input["headers"] as? [String: String])?["authorization"] ?? "Bearer nobody").replacingOccurrences(of: "Bearer ", with: "")
            let path = (try #require(input["url"] as? String)).replacingOccurrences(of: "https://api.poopalz.com", with: "")
            let what = "\(try #require(input["method"] as? String)) \(path)"
            asked.append("\(what) \(who)")
            if offline { return no("offline") }
            let (status, said) = server(what, who: who, body: body)
            if status == 201, let code = body["inviteCode"] { codes.append(code) }
            return yes(["status": status, "headers": [String: String](), "body": 0] as [String: Any], [Data(said.utf8)])
        default: return no("unsupported")
        }
    }

    private func server(_ what: String, who: String, body: [String: String]) -> (Int, String) {
        func error(_ status: Int, _ code: String) -> (Int, String) { (status, #"{"error":{"code":"\#(code)","message":"No."}}"#) }
        if what.hasPrefix("GET /v1/invites/") {
            return what.contains("gone4ever") ? error(404, "invite_not_found")
                : what.contains("myowncode") && who != "nobody" && who != "stale" ? (200, #"{"from":{"name":"Sam","handle":"sam"},"yours":true}"#) : (200, #"{"from":{"name":"Maya","handle":"maya"}}"#)
        }
        switch what {
        case "POST /v1/signin/code": return (202, "{}")
        case "POST /v1/signin": return (200, #"{"token":"fresh","me":{"id":"sam"}}"#)
        case "POST /v1/pals" where who == "nobody" || who == "stale": return error(401, "unauthorized")
        case "POST /v1/pals" where body["inviteCode"] == "myowncode": return error(400, "cannot_pal_self")
        case "POST /v1/pals" where ["k7qp2xwm", "another1"].contains(body["inviteCode"]): return (201, #"{"pal":{"id":"maya","name":"Maya","handle":"maya","since":"2026-12-31T00:00:00.000Z"},"created":true}"#)
        default: return error(404, "not_found")
        }
    }

    var tree: String? { node["id"] as? String }
    var words: [String] { Self.all(node).flatMap { node in ["text", "label", "title"].compactMap { (node["props"] as? [String: Any])?[$0] as? String } } }
    var ids: [String] { Self.all(node).compactMap { $0["id"] as? String } }
    private static func all(_ node: [String: Any]) -> [[String: Any]] { [node] + (node["children"] as? [[String: Any]] ?? []).flatMap(all) }
}
