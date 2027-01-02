import Foundation
#if canImport(PoopalzCore)
import PoopalzCore
#endif
import PoopalzRules
import Testing
@testable import PoopalzPages

/// My Pals and adding one, for somebody who is signed in.
struct RealPalsTests {
    private static let account = #"{"id":"SAM","name":"Sam","handle":"sam","inviteCode":"abc","signIns":["email"],"findable":true,"byPhone":true}"#
    private static let list = """
        {"pals":[{"id":"M","name":"Mia","handle":"mia","streak":3}],"requests":[{"id":"R","name":"Rex","handle":"rex"}],
         "invites":[{"code":"seat1","at":"2027-01-15T07:57:00Z"}],"asked":[],"suggestions":[{"id":"L","name":"Lou","handle":"lou","via":"Mia"}]}
        """

    private func opened(_ phone: [String: Value] = [:], link: String = "pals") throws -> FakeHost {
        try FakeHost(link, phone: FakeHost.sam.merging(phone) { $1 }, keys: FakeHost.samsToken)
    }

    private func full(_ phone: [String: Value] = [:]) throws -> FakeHost {
        var it = try opened(phone)
        try it.answer(200, Self.list)
        try it.answer(200, Self.account)
        #expect(it.job == nil)
        return it
    }

    private static func bytes(_ json: String) -> Value { .fields(["$bytes": .text(Data(json.utf8).base64EncodedString())]) }

    @Test func yoursAreReadAndKeptForTodaysApp() throws {
        var it = try opened(["poopalz.invited.SAM": Self.bytes(#"{"seat1":{"name":"Ivy"}}"#)])
        #expect(it.words.contains("Getting your pals…") && !it.words.contains("Pooping is better with pals") && !it.words.contains("Felix 🔥 4"))
        try it.answer(200, Self.list)
        try it.answer(200, Self.account)
        #expect(it.requests == ["GET /v1/pals", "GET /v1/me"])
        #expect(Set(["Mia 🔥 3", "Rex", "Lou", "Ivy", "Invite sent 3 minutes ago", "Your code: abc"]).isSubset(of: it.words))
        let kept = try #require(it.phone["poopalz.pals"]?["$bytes"]?.text.flatMap { Data(base64Encoded: $0) })
        #if canImport(PoopalzCore)
        #expect(try JSONDecoder.poopalz.decode([Pal].self, from: kept) == [Pal(id: "M", name: "Mia", handle: "mia", streak: 3)])
        #endif

        // Without a network, it opens on what it kept.
        var offline = try FakeHost("pals", phone: it.phone, keys: it.keys)
        #expect(offline.words.contains("Mia 🔥 3"))
        try offline.fail("offline")
        #expect(offline.words.contains("Mia 🔥 3") && offline.phone["poopalz.pals"] == it.phone["poopalz.pals"])
        #expect(!kept.isEmpty)
    }

    @Test func nobodyHearsTheyHaveNoPalsUntilTheServerSaysSo() throws {
        var it = try opened()
        try it.answer(500)
        #expect(!it.words.contains("Pooping is better with pals") && !it.words.contains("Getting your pals…") && it.phone["poopalz.pals"] == nil)
        try it.answer(200, Self.account)
        try it.tell(["type": "event", "event": "shown", "id": "pals"])
        try it.answer(200, #"{"pals":[],"requests":[],"invites":[],"asked":[],"suggestions":[]}"#)
        #expect(it.words.contains("Pooping is better with pals"))
    }

    @Test(arguments: [
        ("request-R-yes", "POST /v1/requests/R/accept", #"{"pal":{"id":"R","name":"Rex","handle":"rex"}}"#, "You and Rex are a duo 🙌"),
        ("request-R-no", "DELETE /v1/requests/R", "{}", nil),
        ("suggestion-L-ask", "POST /v1/requests", #"{"asked":{"name":"Lou","handle":"lou"}}"#, "Asked! You'll be pals when Lou says yes."),
        ("suggestion-L-hide", "DELETE /v1/suggestions/L", "{}", nil),
        ("invited-seat1-back", "DELETE /v1/invites/seat1", "{}", nil),
        ("pals-findable-turn", "PATCH /v1/me", RealPalsTests.account.replacingOccurrences(of: #""findable":true"#, with: #""findable":false"#), nil),
    ])
    func aButtonChangesItOnceTheServerHasIt(button: String, request: String, answer: String, says: String?) throws {
        var it = try full(), failing = it
        try it.press(button)
        #expect(it.requests.last == request && it.prop(button, "busy") as? Bool == true)
        let asked = it.job
        try it.press(button)
        #expect(it.requests.count == 3)
        try it.answer(200, answer, to: asked)
        #expect(it.requests.last == "GET /v1/pals" && it.prop("pals-news", "title") as? String == says)
        #expect(button == "pals-findable-turn" ? it.words.contains("Turn on") : it.prop(button, "label") == nil)

        try failing.press(button)
        try failing.fail("offline")
        #expect(failing.prop(button, "label") != nil && failing.prop(button, "busy") == nil)
        #expect(failing.prop("pals-news", "tone") as? String == "danger")
    }

    @Test func pullingDownGetsWhatsNewAndSaysWhenItCouldnt() throws {
        let pull = ["type": "event", "event": "refresh", "id": "frame"]
        var it = try full()
        try it.tell(pull)
        #expect(it.requests == ["GET /v1/pals", "GET /v1/me", "GET /v1/pals"])
        try it.fail("offline")
        #expect(it.words.contains("Mia 🔥 3") && it.prop("pals-news", "tone") as? String == "danger")
        try it.answer(200, Self.account)

        // The list that comes after it takes that back, but not why a button didn't work.
        var refused = it
        try refused.press("request-R-yes")
        try refused.answer(404, #"{"error":{"code":"request_not_found","message":"They took that back."}}"#)
        try refused.answer(200, Self.list)
        #expect(refused.prop("pals-news", "title") as? String == "They took that back.")

        try it.tell(["type": "event", "event": "shown", "id": "pals"])
        try it.answer(200, Self.list)
        #expect(it.prop("pals-news", "tone") == nil)
        try it.answer(200, Self.account)

        try it.tell(pull)
        try it.answer(200, Self.list.replacingOccurrences(of: "Mia", with: "Mimi"))
        #expect(it.words.contains("Mimi 🔥 3"))

        var empty = try opened()
        try empty.fail("offline")
        try empty.answer(200, Self.account)
        try empty.tell(pull)
        try empty.fail("offline")
        #expect(empty.prop("pals-news", "title") == nil && empty.last["say"] as? String == empty.prop("pals-coming", "text") as? String)
    }

    @Test func aPullEndsWhenThePhoneCantSayWhoIsHere() throws {
        var page = PalList(given: .nothing, now: .now)
        #expect(page.isRefreshing == nil)
        let first = page.hear(Event(id: "pals", name: "shown"), now: .now)
        _ = page.answer(try #require(first).id, .failed("locked"), now: .now)
        #expect(page.isRefreshing == false)
        let again = page.hear(Event(id: "frame", name: "refresh"), now: .now)
        #expect(page.isRefreshing == true)
        // Pulled again meanwhile, it goes on with the first.
        #expect(page.hear(Event(id: "frame", name: "refresh"), now: .now) == nil)
        _ = page.answer(try #require(again).id, .failed("locked"), now: .now)
        #expect(page.isRefreshing == false && page.takeSay() != nil)

        var locked = try full()
        locked.locked = ["api-token"]
        for _ in 0..<2 {
            try locked.tell(["type": "event", "event": "refresh", "id": "frame"])
            #expect(locked.prop("pals-news", "tone") as? String == "danger")
        }
        #expect(locked.requests.count == 2 && locked.words.contains("Mia 🔥 3"))
    }

    @Test func aListFromBeforeAChangeIsNotShownAfterIt() throws {
        var it = try full()
        try it.tell(["type": "event", "event": "shown", "id": "pals"])
        let old = try #require(it.job)
        try it.press("request-R-no")
        try it.answer(200)
        try it.answer(200, Self.list, to: old)
        #expect(!it.words.contains("Rex"))
    }

    @Test func turningOffBeingFoundIsKeptUntilTheServerTakesIt() throws {
        var it = try full()
        try it.press("pals-findable-turn")
        #expect(it.phone["poopalz.findableToSend.SAM"] == .flag(false))
        try it.fail("offline")
        #expect(it.words.contains("Turn off"))

        var again = try FakeHost("pals", phone: it.phone, keys: it.keys)
        #expect(again.requests == ["PATCH /v1/me"])
        #expect(try again.sent()["findable"] == .flag(false))
        try again.answer(200, Self.account.replacingOccurrences(of: #""findable":true"#, with: #""findable":false"#))
        #expect(again.phone["poopalz.findableToSend.SAM"] == nil && again.words.contains("Turn on") && again.prop("pals-news", "title") == nil)
    }

    @Test func aNoStandsWhileAnOlderYesIsStillOnItsWay() throws {
        var it = try opened(["poopalz.findableToSend.SAM": .flag(true)])
        #expect(it.requests == ["PATCH /v1/me"])
        let older = it.job
        try it.press("pals-findable-turn")
        #expect(it.phone["poopalz.findableToSend.SAM"] == .flag(false))
        try it.answer(200, Self.account, to: older)
        #expect(it.requests.last == "PATCH /v1/me" && it.requests.filter { $0 == "PATCH /v1/me" }.count == 2)
        #expect(try it.sent()["findable"] == .flag(false) && it.phone["poopalz.findableToSend.SAM"] == .flag(false))
    }

    @Test func yourOwnInviteIsIgnoredAndABrokenOneIsDead() throws {
        let own = try opened(link: "pals?invite=abc")
        #expect(own.requests == ["GET /v1/pals"] && own.phone["poopalz.pendingInvite"] == nil)
        var broken = try opened(link: "pals?invite=old-code")
        try broken.answer(404, #"{"error":{"code":"invite_not_found","message":"No."}}"#)
        #expect(broken.words.contains("This invite has gone down the drain"))
    }

    @Test func anInviteIsKeptUntilItsAnswered() throws {
        var it = try opened(link: "pals?invite=zed42")
        #expect(it.requests == ["GET /v1/invites/zed42"] && it.phone["poopalz.pendingInvite"] == "zed42")
        try it.answer(200, #"{"from":{"name":"Zed","handle":"zed"}}"#)
        #expect(it.words.contains("Zed (@zed) sent you their link. You'll each know when the other one goes."))
        var dead = it
        try it.answer(200, Self.list)
        try it.answer(200, Self.account)
        try it.press("pals-inviter-yes")
        #expect(try it.requests.last == "POST /v1/pals" && it.sent() == ["inviteCode": "zed42"])
        try it.answer(200, #"{"pal":{"id":"Z","name":"Zed","handle":"zed"},"created":true}"#)
        #expect(it.words.contains("Zed is your pal now 🙌") && !it.words.contains("Add a pal?") && it.phone["poopalz.pendingInvite"] == nil)

        try dead.answer(200, Self.list)
        try dead.answer(200, Self.account)
        try dead.press("pals-inviter-yes")
        try dead.answer(404, #"{"error":{"code":"invite_not_found","message":"No."}}"#)
        #expect(dead.words.contains("This invite has gone down the drain") && dead.phone["poopalz.pendingInvite"] == nil && dead.phone["poopalz.inviteIsDead"] == .flag(true))
    }

    @Test func whoeverIsntSignedInAnymoreLeaves() throws {
        var it = try opened()
        try it.answer(401, #"{"error":{"code":"unauthorized","message":"No."}}"#)
        #expect(it.prop("pals-title", "text") == nil && it.phone["poopalz.pals"] == nil)
    }

    @Test func aNewPalIsWhenItAsksAboutPings() throws {
        var it = try full(["pings": "neverAsked", "poopalz.pushAskedAtDrop": .flag(true)])
        #expect(it.prop("pals-pings-question", "text") == nil)
        try it.press("request-R-yes")
        try it.answer(200, #"{"pal":{"id":"R","name":"Rex","handle":"rex"}}"#)
        #expect((it.prop("pals-pings-question", "text") as? String)?.contains("Rex") == true)
        try it.press("pals-no-ping")
        #expect(it.prop("pals-pings-question", "text") == nil)
    }

    @Test func aBareWordIsACodeFirstAndThenAHandle() throws {
        var it = try full()
        try it.press("pals-add")
        try it.type("gus", in: "addpal-who")
        try it.press("addpal-add")
        #expect(try it.requests.last == "POST /v1/pals" && it.sent() == ["inviteCode": "gus"])
        try it.answer(404, #"{"error":{"code":"invite_not_found","message":"No."}}"#)
        #expect(try it.requests.last == "POST /v1/requests" && it.sent() == ["handle": "gus"])
        var wrong = it
        try it.answer(202, #"{"asked":{"name":"Gus","handle":"gus"}}"#)
        #expect(it.words.contains("Asked! You'll be pals when they say yes.") && it.words.contains("Gus"))

        try wrong.answer(404, #"{"error":{"code":"pal_not_found","message":"Nobody has that handle."}}"#)
        #expect(wrong.prop("addpal-who", "error") as? String == "Nobody has that handle.")
    }

    @Test func whoYouInvited() {
        let now = Date(timeIntervalSince1970: 1_800_000_000), day = 86_400.0
        func pal(_ id: String, days: Double) -> Pal { Pal(id: id, name: id, handle: id, since: now.addingTimeInterval(-days * day)) }
        func invite(_ code: String) -> Invite { Invite(code: code, at: now.addingTimeInterval(-10 * day)) }
        let list = InvitedPerson.list(waiting: [invite("a"), invite("b"), invite("c")], joined: ["new", "old"], asked: [pal("kim", days: 0)],
                                      pals: [pal("new", days: 1), pal("old", days: 8), pal("noa", days: 2), pal("liv", days: 9)], now: now) { ["a": ("NOA", nil), "b": ("Liv", nil)][$0] }
        #expect(list.map(\.id) == ["c", "@kim", "new", "noa"])
        #expect(list.map(\.status) == [.sent(now.addingTimeInterval(-10 * day)), .here, .pals, .pals] && list[0].name == "Someone you invited")
    }
}
