import Foundation
import Testing
@testable import PoopalzPages

/// Made-up people.
@Suite struct FirstRunTests {
    private static let noa = #"{"id":"n","name":"Noa","handle":"noa"}"#
    private static let nobody = #"{"pals":[],"requests":[],"asked":[]}"#
    private static let gone = #"{"error":{"code":"invite_not_found","message":"That invite is gone."}}"#

    /// Somebody new who has just made their account.
    private static func joined(_ path: String = "hello", invite: String? = nil) throws -> FakeHost {
        var it = try FakeHost(path)
        if let invite { try it.answer(200, invite) }
        try it.press("hello-start")
        try it.askForCode()
        try it.letIn(#"{"proof":"made-up","foundBy":["email"]}"#)
        try it.type("Sam", in: "signin-name")
        try it.press("signin-join")
        try it.answer(201, #"{"token":"made-up"}"#)
        return it
    }

    private static func alone() throws -> FakeHost {
        var it = try joined()
        #expect(it.job?.path == "/v1/pals")
        try it.answer(200, nobody)
        return it
    }

    @Test func anInviteSaysWhoAndPairsYouOnceYouveJoined() throws {
        var it = try FakeHost("hello?invite=abc234")
        #expect(it.job?.path == "/v1/invites/abc234?signedOut=1")
        #expect(it.words.contains("Say hi to the pals"))
        try it.answer(200, #"{"from":{"name":"Noa","handle":"noa"}}"#)
        #expect(it.words.contains("Say hi to Noa"))
        #expect(it.prop("hello-invite", "label") == nil)

        it = try Self.joined("hello?invite=abc234", invite: #"{"from":{"name":"Noa","handle":"noa"}}"#)
        #expect(it.job?.path == "/v1/pals")
        #expect(try it.sent() == ["inviteCode": "abc234"])
        try it.answer(201, #"{"pal":\#(Self.noa)}"#)
        #expect(it.words.contains("You and Noa are a duo!"))
        #expect(it.words.contains("Let's go"))
    }

    @Test func aDeadInviteIsSaidAndStopsNobody() throws {
        var it = try FakeHost("hello?invite=abc234")
        try it.answer(404, Self.gone)
        #expect(it.words.contains("This invite has gone down the drain"))
        try it.press("hello-dead-close")
        #expect(!it.words.contains("This invite has gone down the drain"))
        try it.press("hello-start")
        #expect(it.words.contains("Who goes there?"))
    }

    @Test func anInviteNobodyCouldCheckIsStillTriedOnceYouveJoined() throws {
        var it = try FakeHost("hello?invite=abc234")
        try it.fail("offline")
        #expect(it.words.contains("Say hi to the pals"))
        try it.press("hello-start")
        try it.askForCode()
        try it.letIn(#"{"proof":"made-up"}"#)
        try it.type("Sam", in: "signin-name")
        try it.press("signin-join")
        try it.answer(201, #"{"token":"made-up"}"#)
        #expect(try it.sent() == ["inviteCode": "abc234"])
        try it.fail("offline")
        try it.answer(200, Self.nobody)
        try it.press("pal-again")
        #expect(try it.sent() == ["inviteCode": "abc234"])
    }

    @Test func aPastedInviteIsLookedUp() throws {
        var it = try FakeHost("hello")
        try it.type("hello there", in: "hello-invite")
        try it.press("hello-look")
        #expect(it.job == nil)
        #expect(it.prop("hello-invite", "error") != nil)
        try it.type("https://poopalz.com/p/abc234", in: "hello-invite")
        #expect(it.prop("hello-invite", "error") == nil)
        try it.press("hello-invite", event: "submit")
        #expect(it.job?.path == "/v1/invites/abc234?signedOut=1")
        try it.answer(200, #"{"from":{"name":"Noa","handle":"noa"}}"#)
        #expect(it.words.contains("Say hi to Noa"))
    }

    @Test func somebodyComingBackOnlySignsIn() throws {
        var it = try FakeHost("hello")
        try it.press("hello-start")
        try it.askForCode()
        try it.letIn(#"{"token":"made-up","me":{"id":"a"}}"#)
        #expect(it.tree["id"] as? String != "hello")
        #expect(!it.words.contains("Who's your number two?"))
    }

    @Test func somebodyWhoAskedForYouIsOneTapAway() throws {
        var it = try Self.joined()
        try it.answer(200, #"{"pals":[],"requests":[\#(Self.noa)],"asked":[]}"#)
        #expect(it.words.contains("Noa invited you"))
        try it.press("pal-yes-n")
        #expect(it.job?.path == "/v1/requests/n/accept")
        try it.answer(201, #"{"pal":\#(Self.noa)}"#)
        #expect(it.words.contains("You and Noa are a duo!"))
    }

    @Test func aHandleAsksThemAndYouCanGoOnMeanwhile() throws {
        var it = try Self.alone()
        try it.press("pal-another")
        #expect(it.focus == "pal-code")
        try it.type("@noa", in: "pal-code")
        try it.press("pal-add")
        #expect(it.job?.path == "/v1/requests")
        #expect(try it.sent() == ["handle": "noa"])
        try it.answer(202, #"{"asked":{"name":"Noa","handle":"noa"}}"#)
        #expect(it.words.contains("You've asked"))
        #expect(it.words.contains("Start logging while you wait"))
        #expect(it.prop("pal-code", "text") as? String == "")
    }

    @Test func aBareWordIsACodeFirstAndThenAHandle() throws {
        var it = try Self.alone()
        try it.press("pal-another")
        try it.type("noasam", in: "pal-code")
        try it.press("pal-add")
        #expect(try it.sent() == ["inviteCode": "noasam"])
        try it.answer(404, Self.gone)
        #expect(try it.sent() == ["handle": "noasam"])
        try it.answer(404, #"{"error":{"code":"pal_not_found","message":"Nobody has that handle."}}"#)
        #expect(it.prop("pal-code", "error") as? String == "Nobody has that handle.")
        try it.type("https://poopalz.com/p/", in: "pal-code")
        try it.press("pal-add")
        #expect(it.job == nil)
        #expect(it.prop("pal-code", "error") as? String == "That doesn't look like a pal code.")
    }

    @Test func aYesThatCameMeanwhileShowsWhenYouLookAgain() throws {
        var it = try Self.alone()
        try it.tell(["type": "device", "change": "link", "value": "https://app.poopalz.com/hello"])
        #expect(it.job?.path == "/v1/pals")
        try it.answer(200, #"{"pals":[\#(Self.noa)],"requests":[],"asked":[]}"#)
        #expect(it.words.contains("You and Noa are a duo!"))
    }

    @Test(arguments: ["pal-solo", "pal-go"]) func goingOnAsksAboutPooping(_ button: String) throws {
        var it = try Self.alone()
        if button == "pal-go" {
            try it.tell(["type": "device", "change": "link", "value": "https://app.poopalz.com/hello"])
            try it.answer(200, #"{"pals":[\#(Self.noa)],"requests":[],"asked":[]}"#)
        }
        try it.press(button)
        #expect(it.tree["id"] as? String != "hello")
    }

    @Test func madeUpPeopleNeverReachTheServer() throws {
        var it = try FakeHost("hello?step=pal")
        try it.press("pal-yes-noa")
        #expect(it.job == nil)
        #expect(it.words.contains("You and Noa are a duo!"))
        it = try FakeHost("hello?step=name")
        try it.press("signin-handle", event: "submit")
        #expect(it.job == nil)
        #expect(it.words.contains("Who's your number two?"))
    }
}
