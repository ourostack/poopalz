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
        #expect(phone.settings["pending-invite"] == .text("k7qp2xwm"))
        try phone.press("invite-yes")
        #expect(phone.asked.last == "POST /v1/pals made-up")
        #expect(phone.words.contains("Maya is your pal now 🙌"))
        #expect(phone.settings["pending-invite"] == .nothing)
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
        #expect(phone.settings["pending-invite"] == .nothing)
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

    @Test(arguments: ["https://poopalz.com/p/gone4ever", "https://poopalz.com/p/%F0%9F%92%A9"])
    func aDeadInviteSaysSo(link: String) throws {
        var phone = Phone(keys: ["api-token": "made-up"])
        try phone.start()
        try phone.open(link)
        #expect(phone.words.contains("This invite has gone down the drain"))
        #expect((phone.settings["pending-invite"] ?? .nothing) == .nothing)
    }

    @Test func offlineItKeepsTheInviteAndTriesAgain() throws {
        var phone = Phone(keys: ["api-token": "made-up"], offline: true)
        try phone.start(link: Self.link)
        #expect(phone.words.contains("Can't reach Poopalz right now. Try again in a moment."))
        phone.offline = false
        try phone.press("invite-again")
        phone.offline = true
        try phone.press("invite-yes")
        #expect(phone.settings["pending-invite"] == .text("k7qp2xwm"))
        phone.offline = false
        try phone.press("invite-again")
        #expect(phone.words.contains("Maya is your pal now 🙌"))
    }

    @Test func aSignInTheServerForgotIsAskedForAgain() throws {
        var phone = Phone(keys: ["api-token": "stale"])
        try phone.start(link: Self.link)
        #expect(phone.asked == ["GET /v1/invites/k7qp2xwm stale", "GET /v1/invites/k7qp2xwm?signedOut=1 nobody"])
        try phone.press("invite-yes")
        try phone.signIn()
        #expect(phone.words.contains("Maya is your pal now 🙌"))
    }

    @Test func yourOwnLinkAddsNobody() throws {
        var phone = Phone(keys: ["api-token": "made-up"])
        try phone.start(link: "https://poopalz.com/p/myowncode")
        try phone.press("invite-yes")
        #expect(phone.words.contains("That's your own link"))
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
        #expect(phone.settings["pending-invite"] == .text("another1"))
        try phone.press("back")
        #expect(phone.tree == "toilet")
    }
}

/// Does each job as soon as it's asked, as a phone would, until nothing is left.
private struct Phone {
    var keys: [String: String] = [:]
    var settings: [String: Value] = [:]
    var keepsNothing = false
    var offline = false

    /// Each request, with who asked.
    var asked: [String] = []
    var done: [String] = []
    var node: [String: Any] = [:]
    private var brain = Brain()
    private var edits = 0

    init(keys: [String: String] = [:], keepsNothing: Bool = false, offline: Bool = false) { (self.keys, self.keepsNothing, self.offline) = (keys, keepsNothing, offline) }

    mutating func start(link: String? = nil) throws {
        brain = Brain()
        try tell(["type": "start"].merging(link.map { ["link": $0] } ?? [:]) { $1 })
    }

    mutating func open(_ link: String) throws { try tell(["type": "device", "change": "link", "value": link]) }
    mutating func press(_ id: String) throws { try tell(["type": "event", "event": "press", "id": id]) }

    mutating func signIn() throws {
        for (id, text) in [("signin-address", "sam@example.com"), ("signin-send", ""), ("signin-code", "123456")] {
            edits += 1
            if text.isEmpty { try press(id) } else { try tell(["type": "event", "event": "change", "id": id, "value": ["text": text, "edit": edits]]) }
        }
    }

    mutating func tell(_ message: [String: Any], bytes: [Data] = []) throws {
        let json = try JSONSerialization.data(withJSONObject: message.merging(["v": 2, "now": 1_800_000_000_000]) { $1 })
        let reply = try brain.reply(to: Packet(json: json, bytes: bytes))
        let said = try #require(try JSONSerialization.jsonObject(with: reply.json) as? [String: Any])
        node = try #require(said["tree"] as? [String: Any])
        done += said["errandsDone"] as? [String] ?? []
        for job in said["jobs"] as? [[String: Any]] ?? [] {
            let id = try #require(job["id"] as? String), kind = try #require(job["kind"] as? String), input = try #require(job["input"] as? [String: Any])
            let (result, given) = try answer(kind, input, reply.bytes)
            try tell(["type": "answer", "id": id, "result": result], bytes: given)
        }
    }

    private mutating func answer(_ kind: String, _ input: [String: Any], _ bytes: [Data]) throws -> ([String: Any], [Data]) {
        func no(_ why: String) -> ([String: Any], [Data]) { (["ok": false, "error": why], []) }
        func yes(_ value: Any, _ bytes: [Data] = []) -> ([String: Any], [Data]) { (["ok": true, "value": value], bytes) }
        if keepsNothing, kind.hasPrefix("key-") || kind.hasPrefix("setting-") { return no("unsupported") }
        let key = input["key"] as? String ?? ""
        switch kind {
        case "key-read": return keys[key].map { yes(0, [Data($0.utf8)]) } ?? no("missing")
        case "key-write":
            keys[key] = String(decoding: bytes[try #require(input["bytes"] as? Int)], as: UTF8.self)
            return yes(NSNull())
        case "setting-read":
            guard let value = settings[key] else { return no("missing") }
            return yes(value.text ?? NSNull())
        case "setting-write":
            settings[key] = (input["value"] as? String).map(Value.text) ?? .nothing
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
            return yes(["status": status, "headers": [String: String](), "body": 0] as [String: Any], [Data(said.utf8)])
        default: return no("unsupported")
        }
    }

    private func server(_ what: String, who: String, body: [String: String]) -> (Int, String) {
        func error(_ status: Int, _ code: String) -> (Int, String) { (status, #"{"error":{"code":"\#(code)","message":"No."}}"#) }
        if who == "stale" { return error(401, "unauthorized") }
        if what.hasPrefix("GET /v1/invites/") {
            return what.contains("gone4ever") ? error(404, "invite_not_found") : (200, #"{"from":{"name":"Maya","handle":"maya"}}"#)
        }
        switch what {
        case "POST /v1/signin/code": return (202, "{}")
        case "POST /v1/signin": return (200, #"{"token":"fresh","me":{"id":"sam"}}"#)
        case "POST /v1/pals" where who == "nobody": return error(401, "unauthorized")
        case "POST /v1/pals" where body["inviteCode"] == "myowncode": return error(400, "cannot_pal_self")
        case "POST /v1/pals" where body["inviteCode"] == "k7qp2xwm": return (201, #"{"pal":{"id":"maya","name":"Maya","handle":"maya","since":"2026-12-31T00:00:00.000Z"},"created":true}"#)
        default: return error(404, "not_found")
        }
    }

    var tree: String? { node["id"] as? String }
    var words: [String] { Self.all(node).flatMap { node in ["text", "label", "title"].compactMap { (node["props"] as? [String: Any])?[$0] as? String } } }
    private static func all(_ node: [String: Any]) -> [[String: Any]] { [node] + (node["children"] as? [[String: Any]] ?? []).flatMap(all) }
}
