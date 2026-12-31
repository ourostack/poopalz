import Foundation
import Testing
@testable import PoopalzPages

/// Made-up people, and a host that only writes down what it was asked.
@Suite struct SignInTests {
    @Test func aCodeByTextSignsYouIn() throws {
        var it = try Page()
        #expect(it.words.contains("Send me a code"))
        try it.type("(555) 201-0123", in: "signin-address")
        #expect(it.words.contains("Text me a code"))
        try it.press("signin-send")
        #expect(it.job?.kind == "random")
        #expect(it.prop("signin-address", "disabled") as? Bool == true)
        try it.answer(bytes: Data(repeating: 0xab, count: 32))
        let secret = String(repeating: "ab", count: 32)
        #expect(it.job?.url == "https://api.poopalz.com/v1/signin/code")
        #expect(try it.sent() == ["to": "+15552010123", "challenge": SHA256Tests.hashed(secret)])
        try it.answer(202)
        #expect(it.words.contains("We texted a code to (555) 201-0123."))
        #expect(it.focus == "signin-code")

        try it.type("12345", in: "signin-code")
        #expect(it.job == nil)
        try it.type("123456", in: "signin-code")
        #expect(it.job?.url == "https://api.poopalz.com/v1/signin")
        #expect(try it.sent() == ["code": "123456", "verifier": secret])
        try it.answer(200, #"{"token":"made-up","me":{"id":"a"}}"#)
        #expect(it.tree["id"] as? String != "signin")
    }

    @Test func somebodyNewPicksAName() throws {
        var it = try Page.atCode()
        try it.type("123456", in: "signin-code")
        try it.answer(200, #"{"proof":"made-up","foundBy":["email"]}"#)
        #expect(it.words.contains("What should your pals call you?"))
        try it.press("signin-join")
        #expect(it.job == nil)
        #expect(it.prop("signin-name", "error") != nil)
        try it.type(" Sam ", in: "signin-name")
        #expect(it.prop("signin-name", "error") == nil)
        try it.press("signin-name", event: "submit")
        #expect(try it.sent() == ["name": "Sam", "proof": "made-up"])
        try it.answer(409, #"{"error":{"code":"handle_taken","message":"@sam is taken."}}"#)
        #expect(it.prop("signin-handle", "error") as? String == "@sam is taken.")
        try it.type("sam-2", in: "signin-handle")
        try it.press("signin-join")
        #expect(try it.sent()["handle"] == "sam-2")
        try it.answer(201, #"{"token":"made-up"}"#)
        #expect(it.tree["id"] as? String != "signin")
    }

    @Test func aSignInThatRanOutStartsAgain() throws {
        var it = try Page.atCode()
        try it.type("123456", in: "signin-code")
        try it.answer(200, #"{"proof":"made-up"}"#)
        try it.type("Sam", in: "signin-name")
        try it.press("signin-join")
        try it.answer(401, #"{"error":{"code":"proof_expired","message":"That sign-in ran out. Ask for a new one."}}"#)
        #expect(it.words.contains("Who goes there?"))
        #expect(it.words.contains("That sign-in ran out. Ask for a new one."))
        try it.press("signin-send")
        #expect(it.job?.kind == "random")
    }

    @Test func whatIsNeitherIsSaidUntilYouType() throws {
        var it = try Page()
        try it.type("sam@", in: "signin-address")
        try it.press("signin-address", event: "submit")
        #expect(it.job == nil)
        #expect(it.prop("signin-address", "error") != nil)
        try it.type("sam@example.com", in: "signin-address")
        #expect(it.prop("signin-address", "error") == nil)
        #expect(it.words.contains("Email me a code"))
    }

    @Test func aWrongCodeMakesRoomForTheNext() throws {
        var it = try Page.atCode()
        try it.type("111111", in: "signin-code")
        try it.answer(401, Self.wrong)
        #expect(it.words.contains("That code isn't right."))
        #expect(it.prop("signin-code", "text") as? String == "")
        #expect(it.prop("signin-code", "edit") as? String == String(it.edits))
        #expect(it.focus == "signin-code")
        try it.type("222222", in: "signin-code")
        #expect(try it.sent()["code"] == "222222")
    }

    @Test func aCodePutRightWhileTheFirstIsCheckedIsCheckedToo() throws {
        var it = try Page.atCode()
        try it.type("111111", in: "signin-code")
        let first = try #require(it.job)
        try it.type("222222", in: "signin-code")
        #expect(it.job == nil)
        try it.answer(401, Self.wrong, to: first)
        #expect(it.prop("signin-code", "text") as? String == "222222")
        #expect(try it.sent()["code"] == "222222")
    }

    @Test func theSameEditAgainChecksNothingTwice() throws {
        var it = try Page.atCode()
        try it.type("111111", in: "signin-code")
        try it.answer(401, Self.wrong)
        it.edits -= 1
        try it.type("111111", in: "signin-code")
        #expect(it.job == nil)
        #expect(it.prop("signin-code", "text") as? String == "")
    }

    @Test func aCodeNobodyAnsweredStaysAndCanGoAgain() throws {
        var it = try Page.atCode()
        try it.type("123456", in: "signin-code")
        try it.fail("offline")
        #expect(it.words.contains("Can't reach Poopalz right now. Try again in a moment."))
        #expect(it.prop("signin-code", "text") as? String == "123456")
        try it.press("signin-check")
        #expect(try it.sent()["code"] == "123456")
    }

    @Test func anotherCodeCanGoAfterHalfAMinuteWithTheSameSecret() throws {
        var it = try Page.atCode()
        #expect(it.words.contains("Send it again in 30s"))
        #expect(it.wakeAt == it.now + 1000)
        try it.press("signin-again")
        #expect(it.job == nil)
        it.now += 30_000
        try it.tell(["type": "wake"])
        #expect(it.words.contains("Send it again"))
        #expect(it.wakeAt == nil)
        try it.press("signin-again")
        #expect(it.job?.url == "https://api.poopalz.com/v1/signin/code")
    }

    @Test func anotherCodeGoesWhereTheFirstDid() throws {
        var it = try Page()
        try it.type("sam@example.com", in: "signin-address")
        try it.press("signin-send")
        let secret = it.job
        try it.type("sam@example.co", in: "signin-address")
        it.job = secret
        try it.answer(bytes: Data(count: 32))
        #expect(try it.sent()["to"] == "sam@example.com")
        try it.answer(202)
        it.now += 30_000
        try it.press("signin-again")
        #expect(try it.sent()["to"] == "sam@example.com")
    }

    @Test func theFirstCodeCountsWhileAnotherIsSent() throws {
        var it = try Page.atCode()
        it.now += 30_000
        try it.press("signin-again")
        let sending = try #require(it.job)
        try it.type("123456", in: "signin-code")
        #expect(it.job == nil)
        try it.answer(202, to: sending)
        #expect(try it.sent()["code"] == "123456")
    }

    @Test func aCodeTheServerNeverTriedStays() throws {
        var it = try Page.atCode()
        try it.type("123456", in: "signin-code")
        try it.answer(429, #"{"error":{"code":"rate_limited","message":"Slow down a moment."}}"#)
        #expect(it.prop("signin-code", "text") as? String == "123456")
        try it.press("signin-check")
        #expect(try it.sent()["code"] == "123456")
    }

    @Test func aClockPutBackKeepsNobodyWaiting() throws {
        var it = try Page.atCode()
        it.now -= 3_600_000
        try it.tell(["type": "wake"])
        #expect(it.words.contains("Send it again"))
    }

    @Test func goingOfflineIsNoTrouble() throws {
        var it = try Page()
        try it.tell(["type": "device", "change": "network", "value": "offline"])
        try it.tell(["type": "device", "change": "textSize", "value": 1.5])
        #expect(it.words.contains("Who goes there?"))
    }

    @Test func anotherWayKeepsTheAddress() throws {
        var it = try Page.atCode()
        try it.press("signin-other")
        #expect(it.prop("signin-address", "text") as? String == "sam@example.com")
        #expect(it.focus == "signin-address")
    }

    private static let wrong = #"{"error":{"code":"wrong_code","message":"That code isn't right."}}"#
}

@Suite struct SHA256Tests {
    @Test(arguments: [
        ("", "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"),
        ("abc", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"),
        ("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq", "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"),
        (String(repeating: "a", count: 1_000), "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3"),
    ])
    func known(text: String, hash: String) { #expect(Self.hashed(text) == hash) }

    static func hashed(_ text: String) -> String { hex(sha256(text.utf8)) }
}

private struct Page {
    struct Asked {
        var id: String, kind: String
        var url: String?
        var body: Data?
    }

    var brain = Brain()
    var now = 1_800_000_000_000
    var edits = 0
    var last: [String: Any] = [:]
    var tree: [String: Any] = [:]
    var job: Asked?

    init() throws { try tell(["type": "start", "link": "https://app.poopalz.com/signin"]) }

    /// Asked for a code by email, which has gone.
    static func atCode() throws -> Page {
        var page = try Page()
        try page.type("sam@example.com", in: "signin-address")
        try page.press("signin-send")
        try page.answer(bytes: Data(count: 32))
        try page.answer(202)
        return page
    }

    mutating func tell(_ message: [String: Any], bytes: [Data] = []) throws {
        let json = try JSONSerialization.data(withJSONObject: message.merging(["v": 2, "now": now]) { $1 })
        let reply = try brain.reply(to: Packet(json: json, bytes: bytes))
        last = try #require(try JSONSerialization.jsonObject(with: reply.json) as? [String: Any])
        tree = try #require(last["tree"] as? [String: Any])
        let asked = (last["jobs"] as? [[String: Any]])?.first
        job = try asked.map { asked in
            let input = try #require(asked["input"] as? [String: Any])
            return Asked(id: try #require(asked["id"] as? String), kind: try #require(asked["kind"] as? String), url: input["url"] as? String,
                         body: (input["body"] as? Int).map { reply.bytes[$0] })
        }
    }

    mutating func type(_ text: String, in id: String) throws {
        edits += 1
        try tell(["type": "event", "event": "change", "id": id, "value": ["text": text, "edit": edits]])
    }

    mutating func press(_ id: String, event: String = "press") throws { try tell(["type": "event", "event": event, "id": id]) }

    mutating func answer(bytes: Data) throws { try tell(["type": "answer", "id": try #require(job).id, "result": ["ok": true, "value": 0]], bytes: [bytes]) }

    mutating func answer(_ status: Int, _ body: String = "{}", to asked: Asked? = nil) throws {
        let id = try #require(asked ?? job).id
        try tell(["type": "answer", "id": id, "result": ["ok": true, "value": ["status": status, "headers": [:] as [String: String], "body": 0] as [String: Any]]], bytes: [Data(body.utf8)])
    }

    mutating func fail(_ error: String) throws { try tell(["type": "answer", "id": try #require(job).id, "result": ["ok": false, "error": error]]) }

    func sent() throws -> [String: String] { try JSONDecoder().decode([String: String].self, from: try #require(job?.body)) }

    var focus: String? { last["focus"] as? String }
    var wakeAt: Int? { last["wakeAt"] as? Int }
    var nodes: [[String: Any]] { Self.all(tree) }
    var words: [String] { nodes.flatMap { node in ["text", "label", "title"].compactMap { (node["props"] as? [String: Any])?[$0] as? String } } }
    func prop(_ id: String, _ name: String) -> Any? { (nodes.first { $0["id"] as? String == id }?["props"] as? [String: Any])?[name] }

    private static func all(_ node: [String: Any]) -> [[String: Any]] { [node] + (node["children"] as? [[String: Any]] ?? []).flatMap(all) }
}
