import Foundation
#if canImport(PoopalzCore)
import PoopalzCore
#endif
import Testing
@testable import PoopalzPages

/// Who is signed in, kept as today's iPhone app keeps it, and what goes when they leave.
struct LeavingTests {
    private static let drop = "0B8F7A5E-0000-4000-8000-00000000000A"
    private static let log = Data(#"{"entries":[{"id":"\#(drop)"}]}"#.utf8)
    /// What only the person who was here needs.
    private static let whoWasHere: Set = ["registeredToken", "account", "onboarded", "pals", "ownWords", "lastLines", "sawStreaks", "sawReactions", "ranPooping", "poopingDeck", "poopingLast", "poopingMet", "poopingOffer"]
    private static let others: Set = ["backup.PAL", "toShow.PAL"]

    /// Sam's phone, with everything the app keeps on it, and some of what a pal who was here before left.
    private func phone(at path: String = "settings") throws -> FakeHost {
        var it = try FakeHost(path, phone: FakeHost.sam, keys: FakeHost.samsToken)
        for name in Self.whoWasHere.union(["inviteIsDead", "pendingInvite", "pushAsked", "pushAskedAtDrop", "askedPooping"]) where it.phone["poopalz.\(name)"] == nil { it.phone["poopalz.\(name)"] = .flag(true) }
        for name in ["toShow", "toDelete", "findableToSend", "toMove", "zones", "invited", "tooOld"] { it.phone["poopalz.\(name).SAM"] = .list(["a"]) }
        let backup = { (key: String) in Value.fields(["$bytes": .text(Data(#"{"keyID":"\#(key)"}"#.utf8).base64EncodedString())]) }
        it.phone["poopalz.backup.SAM"] = backup("k1")
        it.phone["poopalz.bowl.SAM"] = .list(["b1"])
        it.phone["poopalz.backup.PAL"] = backup("k2")
        it.phone["poopalz.toShow.PAL"] = .list(["b"])
        it.phone["poopalz.rememberWhere"] = .fields(["SAM": .flag(true), "PAL": .flag(true)])
        it.phone["poopalz.registeredToken"] = "0a1b"
        it.phone["poopalz.logOwner"] = "SAM"
        it.phone["poopalz.looseOwner"] = "PAL"
        it.phone["poopalz.lastHere"] = "SAM"
        for key in ["log-key/SAM.k1", "log-key/SAM.bowl.b1", "log-key/PAL.k2"] { it.keys[key] = Data([1]) }
        for file in ["gut-log.json", "gut-log-SAM.json", "gut-log-PAL.json", "loose-gut-log.json"] { it.files[file] = Self.log }
        for file in ["gut-log.json.damaged-1", "outbox.json", "outbox-SAM.json", "pictures/\(Self.drop).jpg"] { it.files[file] = Data([1]) }
        (it.hasExport, it.hasDropsAsleep) = (true, true)
        return it
    }

    private func names(_ it: FakeHost) -> Set<String> { Set(it.phone.keys.map { String($0.dropFirst("poopalz.".count)) }) }
    private func leave(_ it: inout FakeHost, _ question: String) throws {
        try it.press("settings-\(question)")
        try it.press("settings-yes")
    }

    // MARK: Staying signed in

    @Test func whoSignsInIsKeptTheWayTodaysAppReadsIt() throws {
        var it = try FakeHost("hello")
        try it.press("hello-start")
        try it.askForCode()
        try it.letIn(#"{"token":"made-up","me":{"id":"SAM","name":"Sam","handle":"sam","inviteCode":"abc","findable":true,"signIns":["email"],"ideasCode":"secret","later":1}}"#)
        #expect(it.keys["api-token"] == Data("made-up".utf8))
        #expect(it.phone["poopalz.name"] == "Sam")
        let saved = try #require(it.phone["poopalz.account"]?["$bytes"]?.text.flatMap { Data(base64Encoded: $0) })
        // What a newer server says stays. The secrets have other places.
        #expect(try JSONDecoder().decode([String: Value].self, from: saved).keys.sorted() == ["findable", "handle", "id", "inviteCode", "later", "name", "signIns"])
        #if canImport(PoopalzCore)
        #expect(try JSONDecoder().decode(Account.self, from: saved) == Account(id: "SAM", name: "Sam", handle: "sam", inviteCode: "abc", signIns: ["email"], findable: true))
        #endif
        #expect(it.phone["poopalz.onboarded"] == .flag(true))
        #expect(it.words.contains("Feed"))

        // Closed and opened again.
        let again = try FakeHost("", phone: it.phone, keys: it.keys)
        #expect(again.words.contains("Feed"))
    }

    @Test func theAppOpensOnFirstRunUntilItsOver() throws {
        #expect(try FakeHost("").prop("hello-start", "label") != nil)
        var phone = FakeHost.sam
        phone["poopalz.onboarded"] = nil
        let halfway = try FakeHost("", phone: phone, keys: FakeHost.samsToken)
        #expect(!halfway.words.contains("Feed") && halfway.prop("hello-start", "label") == nil)
        #expect(halfway.job?.path?.hasPrefix("/v1/") == true)
    }

    /// The phone can't be read until it's unlocked, which says nothing about who is here.
    @Test func aPhoneThatCantSayDoesntSignAnybodyOut() throws {
        var it = try FakeHost("", phoneAnswers: false)
        for _ in 0..<3 { try it.fail("locked") }
        #expect(it.words.contains("Feed"))
    }

    // MARK: Leaving

    @Test func signingOutKeepsTheLogAndErasesWhoWasHere() throws {
        var it = try phone()
        let before = it
        try leave(&it, "sign-out")
        #expect(names(before).subtracting(names(it)) == Self.whoWasHere.union(["inviteIsDead"]))
        #expect(it.files == before.files)
        #expect(Set(before.keys.keys).subtracting(it.keys.keys) == ["api-token"])
        #expect(!it.hasExport && !it.hasDropsAsleep)
        #expect(it.requests.suffix(1) == ["DELETE /v1/session?device=0a1b"])
        // Signing in shows already, whatever our server says.
        #expect(it.prop("signin-address", "label") != nil)
        #expect(it.last["canBack"] as? Bool == false)
    }

    @Test func deletingTheAccountErasesEverythingOfTheirsAndNothingOfAnyoneElses() throws {
        var it = try phone()
        try leave(&it, "delete-account")
        #expect(it.job?.path == "/v1/me" && it.files.count == 8 && it.phone["poopalz.account"] != nil)
        try it.answer(204, "")
        // When the app was last used is about the phone, as in the iPhone app.
        #expect(names(it) == Self.others.union(["rememberWhere", "looseOwner", "lastHere", "comingBack"]))
        #expect(it.phone["poopalz.lastHere"] == "")
        #expect(it.phone["poopalz.rememberWhere"] == .fields(["PAL": .flag(true)]))
        #expect(Set(it.keys.keys) == ["log-key/PAL.k2"])
        #expect(Set(it.files.keys) == ["gut-log-PAL.json", "loose-gut-log.json"])
        #expect(!it.hasExport && !it.hasDropsAsleep)
        #expect(it.prop("hello-start", "label") != nil)
    }

    @Test(arguments: ["offline", "500", "api-token", "poopalz.account"])
    func anAccountThatCantBeDeletedLosesNothing(why: String) throws {
        var it = try phone()
        it.locked = [why]
        let before = it
        try leave(&it, "delete-account")
        switch why {
        case "offline": try it.fail("offline")
        case "500": try it.answer(500)
        default: #expect(it.job == nil)
        }
        #expect(it.phone == before.phone && it.keys == before.keys && it.files == before.files && it.hasExport)
        #expect(it.words.contains("Your account is still here"))
        it.locked = []
        try it.press("leaving-again")
        #expect(it.job?.path == "/v1/me")
    }

    /// A new phone gets the settings from the old one's backup, and never the token.
    @Test func aPhoneWithTheAccountButNoTokenSignsOutAndCantDeleteIt() throws {
        var it = try phone()
        it.keys["api-token"] = nil
        let before = it
        try leave(&it, "delete-account")
        #expect(it.words.contains("Your account is still here") && it.requests == before.requests)
        #expect(it.phone == before.phone && it.files == before.files)
        try it.open("drop")
        try it.expire()
        while it.job?.path?.hasPrefix("/v1/accounts/") == true { try it.answer(200, #"{"exists":true}"#) }
        #expect(it.prop("signin-address", "label") != nil && it.files == before.files && it.phone["poopalz.account"] == nil)
    }

    /// Opening its page at once would leave the rest of their things here.
    @Test func aLinkWaitsUntilEverythingIsErased() throws {
        var it = try phone()
        try leave(&it, "delete-account")
        let asked = it.job
        try it.open("hello?invite=abc")
        #expect(it.words.contains("Deleting your account"))
        try it.answer(204, "", to: asked)
        #expect(it.phone["poopalz.account"] == nil && it.files["gut-log.json"] == nil)
        #expect(it.requests.last?.contains("abc") == true)
    }

    /// Or the next person to sign in would get it.
    @Test func aLogThatCantBeErasedKeepsItsOwner() throws {
        var it = try phone()
        it.locked = ["gut-log.json"]
        try leave(&it, "delete-account")
        try it.answer(204, "")
        #expect(it.phone["poopalz.logOwner"] == "SAM" && it.phone["poopalz.lastHere"] == "SAM")
        #expect(it.phone["poopalz.account"] == nil)
    }

    @Test(arguments: [true, false])
    func somebodyOurServerDoesntKnowLosesTheirLogOnlyIfTheirAccountIsGone(isGone: Bool) throws {
        var it = try phone()
        let before = it
        try it.tell(["type": "start", "link": "https://app.poopalz.com/drop"])
        try it.expire()
        var asked: [String] = []
        while let path = it.job?.path, path.hasPrefix("/v1/accounts/") {
            asked.append(path)
            try it.answer(200, #"{"exists":\#(!(isGone && path.hasSuffix("SAM")))}"#)
        }
        #expect(asked == ["/v1/accounts/PAL", "/v1/accounts/SAM"])
        #expect(it.phone["poopalz.account"] == nil && it.keys["api-token"] == nil)
        #expect(it.files["gut-log-PAL.json"] != nil && it.keys["log-key/PAL.k2"] != nil)
        #expect((it.files["gut-log.json"] == nil) == isGone)
        if !isGone { #expect(it.files == before.files) }
        #expect(it.prop("signin-address", "label") != nil)
    }

    /// Nobody can send somebody a link that signs them out.
    @Test(arguments: ["leaving", "leaving?why=signOut", "leaving?why=deleteAccount"])
    func aLinkErasesNothing(link: String) throws {
        var it = try phone()
        let before = it
        try it.open(link)
        #expect(it.keys == before.keys && it.files == before.files && it.phone["poopalz.account"] != nil)
        #expect(!it.requests.contains { $0.hasPrefix("DELETE") })
    }
}

private extension FakeHost {
    /// Our server says it doesn't know them to whatever Drop asks it.
    mutating func expire() throws {
        for _ in 0..<5 where job?.path?.hasPrefix("/v1/accounts/") != true { try answer(401, #"{"error":"unauthorized"}"#) }
    }
}
