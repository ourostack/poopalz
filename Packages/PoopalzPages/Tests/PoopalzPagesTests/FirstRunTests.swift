import Foundation
import Testing
@testable import PoopalzPages

/// Made-up people.
@Suite struct FirstRunTests {
    private static let noa = #"{"id":"n","name":"Noa","handle":"noa"}"#
    private static let nobody = #"{"pals":[],"requests":[],"asked":[]}"#
    private static let gone = #"{"error":{"code":"invite_not_found","message":"That invite is gone."}}"#

    /// Somebody new who has just made their account.
    private static func joined(_ path: String = "hello", invite: String? = nil, answer: String = #"{"token":"made-up"}"#, phone: [String: Value] = [:]) throws -> FakeHost {
        var it = try FakeHost(path, phone: phone)
        if let invite { try it.answer(200, invite) }
        try it.press("hello-start")
        try it.askForCode()
        try it.letIn(#"{"proof":"made-up","foundBy":["email"]}"#)
        try it.type("Sam", in: "signin-name")
        try it.press("signin-join")
        try it.answer(201, answer)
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
        try it.comeBack()
        #expect(it.words.contains("To all 2 pals"))
    }

    @Test func somebodyComingBackWaitsUntilTheirInviteIsAnswered() throws {
        var it = try FakeHost("hello?invite=abc234")
        try it.answer(200, #"{"from":{"name":"Noa","handle":"noa"}}"#)
        try it.comeBack()
        #expect(it.words.contains("Adding Noa"))
        try it.answer(429, #"{"error":{"code":"rate_limited","message":"Slow down a moment."}}"#)
        #expect(it.words.contains("You're in, but Noa isn't added yet"))
        #expect(it.words.contains("Slow down a moment."))
        try it.press("pal-again")
        #expect(try it.sent() == ["inviteCode": "abc234"])
        try it.answer(201, #"{"pal":\#(Self.noa)}"#)
        #expect(it.words.contains("To all 2 pals"))
    }

    @Test func somebodyComingBackHearsThatTheirInviteDied() throws {
        var it = try FakeHost("hello?invite=abc234")
        try it.fail("offline")
        try it.comeBack()
        try it.answer(404, Self.gone)
        #expect(it.words.contains("This invite has gone down the drain"))
        try it.press("hello-dead-close")
        #expect(it.words.contains("To all 2 pals"))
    }

    @Test func aBusyServerDoesntLoseTheInviteAndANoDoes() throws {
        for (status, again) in [(429, true), (503, true), (400, false)] {
            var it = try Self.joined("hello?invite=abc234", invite: #"{"from":{"name":"Noa","handle":"noa"}}"#)
            try it.answer(status, #"{"error":{"code":"other","message":"Not now."}}"#)
            #expect(it.words.contains("Not now."))
            #expect(it.words.contains("Try again") == again)
        }
    }

    @Test func aSecondInviteTakesTheFirstOnesPlace() throws {
        var it = try FakeHost("hello?invite=abc234")
        let first = try #require(it.job)
        try it.open("hello?invite=xyz789")
        let second = try #require(it.job)
        try it.answer(200, #"{"from":{"name":"Maya","handle":"maya"}}"#, to: second)
        try it.answer(404, Self.gone, to: first)
        #expect(it.words.contains("Say hi to Maya"))
        #expect(!it.words.contains("This invite has gone down the drain"))
        try it.open("hello?invite=abc234")
        #expect(it.words.contains("Say hi to the pals"))
    }

    @Test func anInviteThatComesWhileTheFirstIsAddedIsAddedToo() throws {
        var it = try Self.joined("hello?invite=abc234", invite: #"{"from":{"name":"Noa","handle":"noa"}}"#)
        let first = try #require(it.job)
        try it.open("hello?invite=xyz789")
        let second = try #require(it.job)
        #expect(try it.sent() == ["inviteCode": "xyz789"])
        try it.answer(201, #"{"pal":\#(Self.noa)}"#, to: first)
        #expect(it.job == nil)
        try it.answer(201, #"{"pal":{"id":"m","name":"Maya","handle":"maya"}}"#, to: second)
        #expect(it.words.contains("You and Maya are a duo!"))
    }

    @Test(arguments: [true, false]) func aBrokenLinkWhileTheFirstIsAddedLeavesAWayOn(isNew: Bool) throws {
        let noa = #"{"from":{"name":"Noa","handle":"noa"}}"#
        var it = try isNew ? Self.joined("hello?invite=abc234", invite: noa) : FakeHost("hello?invite=abc234")
        if !isNew {
            try it.answer(200, noa)
            try it.comeBack()
        }
        let first = try #require(it.job)
        try it.open("hello?invite=!")
        try it.answer(201, #"{"pal":\#(Self.noa)}"#, to: first)
        #expect(it.words.contains("This invite has gone down the drain"))
        try it.press("hello-dead-close")
        #expect(it.words.contains(isNew ? "You and Noa are a duo!" : "To all 2 pals"))
    }

    @Test func aPastedInviteNobodyCouldCheckIsStillAdded() throws {
        var it = try FakeHost("hello")
        try it.type("abc234", in: "hello-invite")
        try it.press("hello-look")
        try it.fail("offline")
        #expect(it.prop("hello-invite", "error") as? String == "Can't reach Poopalz right now. Try again in a moment.")
        try it.comeBack()
        #expect(try it.sent() == ["inviteCode": "abc234"])
    }

    @Test func askingSomebodyElseKeepsTheInviteToTryAgain() throws {
        var it = try Self.joined("hello?invite=abc234", invite: #"{"from":{"name":"Noa","handle":"noa"}}"#)
        try it.fail("offline")
        try it.answer(200, Self.nobody)
        try it.press("pal-another")
        try it.type("@maya", in: "pal-code")
        try it.press("pal-add")
        #expect(it.words.contains("Try again"))
    }

    @Test func aBrokenInviteIsDead() throws {
        let it = try FakeHost("hello?invite=!")
        #expect(it.job == nil)
        #expect(it.words.contains("This invite has gone down the drain"))
    }

    @Test func aListFromBeforeAYesDoesntUndoIt() throws {
        var it = try Self.joined()
        try it.answer(200, #"{"pals":[],"requests":[\#(Self.noa)],"asked":[]}"#)
        try it.open("hello")
        let old = try #require(it.job)
        try it.press("pal-yes-n")
        try it.answer(201, #"{"pal":\#(Self.noa)}"#)
        try it.answer(200, #"{"pals":[],"requests":[\#(Self.noa)],"asked":[]}"#, to: old)
        #expect(it.words.contains("You and Noa are a duo!"))
    }

    @Test func lettingPalsFindYouIsAskedAgainWhenItDidntTake() throws {
        var it = try Self.joined(answer: #"{"token":"made-up","findable":false}"#)
        #expect(it.job?.path == "/v1/me")
        #expect(try it.sent()["findable"] == .flag(true))
        try it.fail("offline")
        #expect(it.job?.path == "/v1/pals")
        try it.answer(200, Self.nobody)
        try it.open("hello")
        #expect(it.job?.path == "/v1/me")
        try it.answer(200, #"{"findable":true}"#)
        #expect(it.job?.path == "/v1/pals")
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
        try it.open("hello")
        #expect(it.job?.path == "/v1/pals")
        try it.answer(200, #"{"pals":[\#(Self.noa)],"requests":[],"asked":[]}"#)
        #expect(it.words.contains("You and Noa are a duo!"))
    }

    @Test(arguments: ["pal-solo", "pal-go"]) func goingOnOffersPoopingAndThenTheWheel(_ button: String) throws {
        var it = try Self.alone()
        if button == "pal-go" {
            try it.open("hello")
            try it.answer(200, #"{"pals":[\#(Self.noa)],"requests":[],"asked":[]}"#)
        }
        try it.press(button)
        #expect(it.job?.kind == "App.Pooping")
        // Only an iPhone can do that.
        try it.fail("unsupported")
        #expect(it.words.contains("To all 2 pals"))
    }

    // MARK: Pings

    private static let duo = #"{"pals":[\#(noa)],"requests":[],"asked":[]}"#
    private static let question = "Want to know when Noa drops one?"

    private static func paired(_ phone: [String: Value]) throws -> FakeHost {
        var it = try joined(phone: phone)
        try it.answer(200, duo)
        return it
    }

    @Test(arguments: ["on", "off"]) func aYesAsksThePhoneAndGoesOnWhateverItSays(says: String) throws {
        var it = try Self.paired(["pings": "neverAsked", "says": .text(says)])
        #expect(it.words.contains(Self.question) && !it.words.contains("Let's go"))
        try it.press("pings-yes")
        #expect(it.phone["pings"] == .text(says) && it.phone["poopalz.pushAsked"] == .flag(true))
        #expect(it.job?.kind == "App.Pooping")
    }

    @Test func notNowIsKeptAndGoesOn() throws {
        var it = try Self.paired(["pings": "neverAsked"])
        try it.press("pings-no")
        #expect(it.phone["pings"] == "neverAsked" && it.phone["poopalz.pushAsked"] == .flag(true))
        #expect(it.phone["poopalz.pushAskedAtDrop"] == nil)
        #expect(it.job?.kind == "App.Pooping")
    }

    @Test func thePageHoldsStillWhileThePhoneAsksAndStillHasAWayOn() throws {
        var it = try Self.paired(["pings": "neverAsked"])
        try it.press("pings-yes")
        #expect(it.words.contains(Self.question) && it.prop("pings-yes", "busy") as? Bool == true)
        let asks = try #require(it.job)
        #expect(asks.kind == "App.Pings")
        try it.press("pings-no")
        #expect(it.job?.kind == "App.Pooping")
        try it.fail("unsupported")
        #expect(it.words.contains("To all 2 pals"))
        try it.tell(["type": "answer", "id": asks.id, "result": ["ok": true, "value": ["pings": "on"]]])
        #expect(it.words.contains("To all 2 pals"))
    }

    @Test(arguments: [["pings": "on"], ["pings": "off"], [:], ["pings": "neverAsked", "poopalz.pushAsked": .flag(true)]] as [[String: Value]])
    func nobodyIsAskedWhoWasOrWhereThereAreNone(phone: [String: Value]) throws {
        let it = try Self.paired(phone)
        #expect(!it.words.contains(Self.question) && it.words.contains("Let's go"))
        var back = try FakeHost("hello", phone: phone)
        try back.comeBack()
        #expect(back.words.contains("To all 2 pals"))
    }

    @Test func somebodyYouAskedIsAReasonToo() throws {
        var it = try Self.joined(phone: ["pings": "neverAsked", "says": "on"])
        try it.answer(200, Self.nobody)
        #expect(!it.words.contains("Yes, ping me"))
        try it.press("pal-another")
        try it.type("@noa", in: "pal-code")
        try it.press("pal-add")
        try it.answer(202, #"{"asked":{"name":"Noa","handle":"noa"}}"#)
        #expect(it.words.contains("Want to know when Noa says yes?"))
        try it.press("pings-yes")
        #expect(!it.words.contains("Yes, ping me") && it.words.contains("You've asked"))
        try it.open("hello")
        try it.answer(200, Self.duo)
        #expect(it.words.contains("You and Noa are a duo!") && !it.words.contains(Self.question))
    }

    @Test(arguments: ["pings-yes", "pings-no"]) func somebodyComingBackIsAskedBeforeTheWheel(_ button: String) throws {
        var it = try FakeHost("hello", phone: ["pings": "neverAsked", "says": "on"])
        try it.comeBack()
        #expect(it.words.contains("Want to know when your pals poo?"))
        try it.press(button)
        #expect(it.phone["pings"] == (button == "pings-yes" ? "on" : "neverAsked"))
        #expect(it.words.contains("To all 2 pals"))
    }

    @Test func aTabOnAnIPhoneSaysOnceHowToGetPings() throws {
        var it = try Self.paired(["pings": "homeScreen"])
        #expect(it.words.contains(Self.question) && it.words.contains { $0.contains("Add to Home Screen") })
        #expect(!it.words.contains("Yes, ping me") && !it.words.contains("Let's go"))
        try it.press("pings-got-it")
        #expect(it.phone["poopalz.pushAsked"] == .flag(true))
        #expect(it.job?.kind == "App.Pooping")
        it = try Self.paired(["pings": "homeScreen", "poopalz.pushAsked": .flag(true)])
        #expect(!it.words.contains(Self.question) && it.words.contains("Let's go"))
    }

    @Test func aTabOnAnIPhoneSaysItToSomebodyWaitingForAPal() throws {
        var it = try Self.joined(phone: ["pings": "homeScreen"])
        try it.answer(200, Self.nobody)
        try it.press("pal-another")
        try it.type("@noa", in: "pal-code")
        try it.press("pal-add")
        try it.answer(202, #"{"asked":{"name":"Noa","handle":"noa"}}"#)
        #expect(it.words.contains { $0.contains("Add to Home Screen") })
        try it.press("pings-got-it")
        #expect(!it.words.contains { $0.contains("Add to Home Screen") } && it.words.contains("You've asked"))
    }

    @Test func aTabOnAnIPhoneSaysItBeforeTheWheel() throws {
        var it = try FakeHost("hello", phone: ["pings": "homeScreen"])
        try it.comeBack()
        #expect(it.words.contains("Want to know when your pals poo?") && it.words.contains { $0.contains("Add to Home Screen") })
        try it.press("pings-got-it")
        #expect(it.phone["poopalz.pushAsked"] == .flag(true))
        #expect(it.words.contains("To all 2 pals"))
    }

    @Test func aBrokenInviteIsReadBeforeSomebodyComingBackGoesOn() throws {
        var it = try FakeHost("hello", phone: ["pings": "neverAsked"])
        try it.comeBack()
        try it.open("hello?invite=!")
        #expect(it.words.contains("This invite has gone down the drain"))
        try it.press("hello-dead-close")
        #expect(it.words.contains("Want to know when your pals poo?"))
    }

    @Test func madeUpPeopleNeverReachTheServer() throws {
        var it = try FakeHost("hello?step=pal")
        try it.press("pal-yes-noa")
        #expect(it.job == nil)
        #expect(it.words.contains("You and Noa are a duo!"))
        it = try FakeHost("hello?step=invited")
        try it.press("hello-start")
        try it.type("Sam", in: "signin-name")
        #expect(it.job == nil)
        try it.press("signin-handle", event: "submit")
        #expect(it.job == nil)
        #expect(it.words.contains("Who's your number two?"))
    }
}
