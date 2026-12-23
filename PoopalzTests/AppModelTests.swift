import Foundation
import SwiftUI
import Testing
@testable import Poopalz
import PoopalzCore

@MainActor
struct AppModelTests {
    let defaults: UserDefaults
    let dir: URL

    init() {
        let suite = "poopalz.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    }

    func model(_ fake: FakePoopalzService = FakePoopalzService(seed: .crowd())) -> AppModel {
        AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults)
    }

    /// iOS's side of notifications, remembering what it was asked.
    @MainActor final class Phone {
        var answered = false
        var says = true
        var asked = 0
        var registered = 0
        var permission: PushPermission {
            PushPermission(canAsk: { !self.answered }, ask: { self.asked += 1; self.answered = true; return self.says },
                           register: { if self.answered && self.says { self.registered += 1 } })
        }
    }

    func model(_ fake: FakePoopalzService, _ phone: Phone) -> AppModel {
        AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, permission: phone.permission)
    }

    private func until(_ ready: () -> Bool) async {
        for _ in 0..<200 where !ready() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    /// A pal can join minutes after the invite, so the question can't wait for the end of first run.
    @Test func theFirstInviteAsksAboutNotificationsBeforeAnyoneCanJoin() async throws {
        let phone = Phone()
        let model = model(FakePoopalzService(), phone)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await model.createAccount(name: "Ari", handle: "poopalz_ari")
        #expect(model.pushAsk == nil)
        model.step = .duo
        model.inviteSent(try await model.invite(.init(name: "Oren", contact: "+15550100")))
        await until { model.pushAsk != nil }
        #expect(model.step == .duo)
        #expect(model.pushAsk == .joins("Oren"))
        await model.enableNotifications()
        #expect((phone.asked, phone.registered) == (1, 1))
        model.pushAsk = nil
        model.linkShared()
        try await Task.sleep(for: .milliseconds(50))
        #expect(model.pushAsk == nil)
    }

    @Test func aSharedLinkAndAnAskByHandleAskToo() async throws {
        let phone = Phone()
        let link = model(FakePoopalzService(), phone)
        await join(link)
        link.linkShared()
        await until { link.pushAsk != nil }
        #expect(link.pushAsk == .joins(nil))
        link.wipeLocal()
        link.pushAsk = nil
        await join(link)
        try await link.ask(handle: "ari")
        #expect(link.pushAsk == .saysYes("@ari"))
    }

    @Test func joiningFromAnInviteLeavesTheQuestionToTheDuoPage() async throws {
        let model = model(FakePoopalzService(seed: .init(invites: FakePoopalzService.Seed.crowd().invites)), Phone())
        model.pendingInvite = "oren4242"
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await model.createAccount(name: "Ari", handle: "poopalz_ari")
        #expect(model.pals.count == 1)
        #expect(model.step == .duo)
        #expect(!model.pushAsked)
        #expect(model.pushAsk == nil)
    }

    @Test func notNowIsAskedOnceMoreAtTheFirstDrop() async throws {
        let phone = Phone()
        let model = model(FakePoopalzService(), phone)
        await join(model)
        model.skipNotifications()
        await model.askForPushAfterDrop()
        #expect(model.pushAsk == .pals)
        model.pushAsk = nil
        await model.askForPushAfterDrop()
        #expect(model.pushAsk == nil)
    }

    @Test func someoneWhoAnsweredIOSIsNeverAskedAgain() async throws {
        let phone = Phone()
        (phone.answered, phone.says) = (true, false)
        let model = model(FakePoopalzService(), phone)
        await join(model)
        model.linkShared()
        try await Task.sleep(for: .milliseconds(50))
        await model.askForPushAfterDrop()
        #expect(model.pushAsk == nil)
    }

    /// Signs in as someone new and gets through first run.
    private func join(_ model: AppModel, handle: String = "poopalz_ari") async {
        try? await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try? await model.createAccount(name: "Ari", handle: handle)
        model.finishOnboarding()
    }

    @Test func firstRunSignsInPicksAHandleAndOffersADuo() async throws {
        let model = model(FakePoopalzService())
        #expect(model.step == .hello)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        #expect(model.step == .profile)
        await #expect(throws: PoopalzServiceError.self) { try await model.createAccount(name: "Ari", handle: "ari") }
        #expect(model.step == .profile)
        try await model.createAccount(name: "Ari", handle: "turd_ferguson")
        #expect(model.step == .whoInvited)
        #expect(model.account?.handle == "turd_ferguson")
        #expect(!model.isOnboarded)
        model.finishOnboarding()
        #expect(model.isOnboarded)
        #expect(self.model().isOnboarded)
    }

    @Test func comingBackOnlySignsIn() async throws {
        let account = Account(id: "u1", name: "Ari", handle: "ari_m", inviteCode: "code1234", signIns: ["apple"])
        let model = model(FakePoopalzService(seed: .crowd(), account: account))
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        #expect(model.step == .notifications)
        #expect(model.account?.handle == "ari_m")
        #expect(model.pals.count == 3)
    }

    @Test func anAccountFromBeforeSignInKeepsEverything() async throws {
        let old = Account(id: "u1", name: "Ari", handle: "ari-7k2", inviteCode: "code1234")
        defaults.set(try JSONEncoder.poopalz.encode(old), forKey: "poopalz.account")
        defaults.set("Ari", forKey: "poopalz.name")
        defaults.set(true, forKey: "poopalz.pushAsked")
        let model = model(FakePoopalzService(seed: .crowd(), account: old))
        #expect(model.step == .signIn)
        #expect(!model.isOnboarded)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        #expect(model.isOnboarded)
        #expect(model.account?.handle == "ari-7k2")
        #expect(model.pals.count == 3)
    }

    @Test func anEmailedLinkOpensOnlyHere() async throws {
        let fake = FakePoopalzService()
        let link = URL(string: "https://poopalz.com/signin#\(String(repeating: "a", count: 43))")!
        let model = model(fake)
        model.open(link)
        try await wait { model.stepError != nil }
        try await model.sendSignInCode(to: "ari@example.com")
        #expect(model.stepError == nil)
        model.open(link)
        try await wait { model.step == .profile }
    }

    @Test func aCodeWorksOnlyWhereItWasAskedFor() async throws {
        let model = model(FakePoopalzService())
        await #expect(throws: PoopalzServiceError.self) { try await model.signIn(code: FakePoopalzService.code) }
        try await model.sendSignInCode(to: "+15552010123")
        await #expect(throws: PoopalzServiceError.self) { try await model.signIn(code: "000000") }
        #expect(model.step != .profile)
        try await model.signIn(code: FakePoopalzService.code)
        #expect(model.step == .profile)
    }

    @Test func anInviteBringsItsPal() async throws {
        let model = model(FakePoopalzService(seed: .init(invites: FakePoopalzService.Seed.crowd().invites)))
        model.open(URL(string: "https://poopalz.com/p/oren4242")!)
        try await wait { model.inviter?.name == "Oren" }
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await model.createAccount(name: "Ari", handle: "turd_ferguson")
        #expect(model.pals.map(\.name) == ["Oren"])
        #expect(model.pendingInvite == nil)
        #expect(model.step == .duo, "nobody asks who invited you when the invite came along")
        guard case .joined(let pal, _)? = model.feedEntries.first else { return #expect(Bool(false), "the feed should say Oren joined") }
        #expect(pal.name == "Oren")
    }

    @Test func anInviteOpenedOfflineSaysWhoSentItOnceTheNetworkIsBack() async throws {
        let fake = FakePoopalzService(seed: .init(invites: FakePoopalzService.Seed.crowd().invites))
        await fake.setOffline(true)
        let model = model(fake)
        model.open(URL(string: "https://poopalz.com/p/oren4242")!)
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.inviter == nil)
        await fake.setOffline(false)
        try await wait { model.inviter?.name == "Oren" }
    }

    /// Hide My Email, and nothing on the clipboard: you're asked, and the link in the text still works.
    @Test func someoneWhoLostTheirInviteIsAskedWhoSentIt() async throws {
        let model = model(FakePoopalzService(seed: .init(invites: FakePoopalzService.Seed.crowd().invites)))
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await model.createAccount(name: "Lee", handle: "lee_test")
        #expect(model.step == .whoInvited)
        model.open(URL(string: "https://poopalz.com/p/oren4242")!)
        try await wait { model.step == .duo }
        #expect(model.pals.map(\.name) == ["Oren"])
        #expect(model.pendingInvite == nil)
    }

    @Test func anInviteOutlivesTheAppBeingClosed() async throws {
        let fake = FakePoopalzService(seed: .init(invites: FakePoopalzService.Seed.crowd().invites))
        model(fake).open(URL(string: "https://poopalz.com/p/oren4242")!)
        let relaunched = model(fake)
        await relaunched.resumeInvite()
        #expect(relaunched.inviter?.name == "Oren")
        try await relaunched.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await relaunched.createAccount(name: "Ari", handle: "turd_ferguson")
        #expect(relaunched.pals.map(\.name) == ["Oren"])
        #expect(relaunched.step == .duo)
        #expect(model(fake).pendingInvite == nil)
    }

    @Test func aPastedInviteCountsOnlyWithAPalBehindIt() async throws {
        let model = model(FakePoopalzService(seed: .init(invites: FakePoopalzService.Seed.crowd().invites)))
        #expect(await !model.claimInvite("groceries"))
        #expect(model.pendingInvite == nil)
        #expect(await model.claimInvite("https://poopalz.com/p/oren4242"))
        #expect(model.inviter?.name == "Oren")
        #expect(model.pendingInvite == "oren4242")
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await model.createAccount(name: "Ari", handle: "turd_ferguson")
        #expect(model.step == .duo)
    }

    @Test func anInviteWaitsUntilItsPalJoins() async throws {
        let fake = FakePoopalzService()
        let model = model(fake)
        await join(model)
        let sam = AppModel.Invitee(name: "Sam", contact: "+15550100")
        let invite = try await model.invite(sam)
        model.inviteSent(invite)
        #expect(model.waiting == [invite])
        #expect(model.invited[invite.code] == sam)

        let second = try await model.invite(.init(name: "Kim", contact: "kim@example.com"))
        try await model.cancelInvite(second.code)
        #expect(model.invited.count == 1)

        await fake.palJoins(Pal(id: "pal-sam", name: "Sammy", handle: "sam"))
        await model.refreshPals()
        #expect(model.waiting.isEmpty)
        #expect(model.invited.isEmpty)
        #expect(model.justJoined?.name == "Sammy")
    }

    /// Everyone you invited is on one list until they say yes, and for a week after.
    @Test func theInvitedListSaysWhereEveryoneIs() async throws {
        let old = Date().addingTimeInterval(-3600)
        var seed = FakePoopalzService.Seed(pals: [Pal(id: "p1", name: "Maya", since: Date()), Pal(id: "p2", name: "sam", since: Date())])
        seed.made = [Invite(code: "kim1", at: old), Invite(code: "noa1", at: old, here: true), Invite(code: "maya1", at: old, joinedId: "p1")]
        let model = model(FakePoopalzService(seed: seed))
        await join(model)
        // Sam got a text, then joined and added you by handle, so the invite itself never heard.
        model.inviteSent(try await model.invite(.init(name: "Sam", contact: "+15550100")))
        try await model.ask(handle: "joshm", person: .init(name: "Josh", contact: "+15550101"))
        await model.refreshPals()
        #expect(model.inviteList.contains { $0.id == "noa1" && $0.status == .here })
        #expect(model.inviteList.contains { $0.id == "@joshm" && $0.status == .here && $0.invite == nil })
        #expect(model.inviteList.filter { $0.status == .pals }.map(\.name) == ["Maya"], "Sam's invite is newer than Sam here, so it isn't his")

        let kim = try #require(model.inviteList.first { $0.id == "kim1" })
        #expect(kim.status == .sent(old))
        #expect(model.canNudge(kim))
        model.nudged(kim)
        let nudged = try #require(model.inviteList.first { $0.id == "kim1" })
        #expect(!model.canNudge(nudged), "once a day")
    }

    @Test func aPalWhoJoinedWithoutTheInviteStillSettlesIt() async throws {
        let fake = FakePoopalzService(seed: .init(invites: ["byhandle": Pal(id: "p-sam", name: "Sam", handle: "sam")]))
        let model = model(fake)
        await join(model)
        model.inviteSent(try await model.invite(.init(name: "Sam", contact: "+15550100")))
        _ = try await model.addPal(code: "byhandle")
        await model.refreshPals()
        #expect(model.inviteList.map(\.status) == [.pals])
    }

    @Test func aPalCanBeAddedByHandleCodeOrLink() async throws {
        var seed = FakePoopalzService.Seed(invites: FakePoopalzService.Seed.crowd().invites)
        seed.requests = [Pal(id: "pal-dana", name: "Dana", handle: "danaflush"), Pal(id: "pal-pest", name: "Pest", handle: "pest")]
        let model = model(FakePoopalzService(seed: seed))
        await join(model)
        await model.refreshPals()
        #expect(try await model.addPal(byAny: "oren4242")?.name == "Oren")
        #expect(try await model.addPal(byAny: "joshm") == nil, "Josh has to say yes")
        #expect(try await model.addPal(byAny: "@DanaFlush")?.name == "Dana", "Dana had already asked")
        #expect(model.pals.map(\.name).sorted() == ["Dana", "Oren"])
        try await model.answer(try #require(model.requests.first), yes: false)
        #expect(model.requests.isEmpty)
        #expect(model.pals.count == 2)
        await #expect(throws: PoopalzServiceError.self) { _ = try await model.addPal(byAny: "nobody_at_all") }
    }

    @Test func aSuggestionGoesOnceItsHiddenOrAsked() async throws {
        var seed = FakePoopalzService.Seed.crowd()
        seed.suggestions.append(Suggestion(id: "pal-gus", name: "Gus", handle: "gusty", via: "Maya"))
        let model = model(FakePoopalzService(seed: seed))
        await join(model)
        await model.refreshPals()
        #expect(model.suggestions.count == 2)
        try await model.hide(model.suggestions[1])
        #expect(try await model.ask(handle: "leewhiz") == nil, "Lee has to say yes")
        #expect(model.suggestions.isEmpty)
        #expect(model.account?.findable != true, "Off until you turn it on")
        try await model.setFindable(true)
        #expect(model.account?.findable == true)
    }

    @Test func aBlockedPalLeavesTheFeed() async throws {
        let model = model()
        await join(model)
        await model.refreshPals()
        await model.refreshFeed()
        let ethan = try #require(model.pals.first { $0.name == "Ethan" })
        try await model.block(ethan, report: true)
        #expect(!model.pals.contains(ethan))
        #expect(!model.feed.contains { $0.from.id == ethan.id })
    }

    @Test func signingOutKeepsTheLog() async {
        let model = model()
        await join(model)
        _ = await model.drop(.goodOl, to: .all)
        await model.signOut()
        #expect(!model.isOnboarded)
        #expect(model.step == .signIn)
        #expect(model.pals.isEmpty)
        #expect(model.log.count == 1)
    }

    @Test func theNextPersonNeverSendsTheLastOnesDrops() async {
        let fake = FakePoopalzService()
        let model = model(fake)
        await join(model)
        await fake.setOffline(true)
        _ = await model.drop(.goodOl, to: .all)
        #expect(model.outbox.count == 1)
        await model.signOut()
        #expect(model.outbox.isEmpty)
    }

    @Test func anInviteOpenedOfflineSaysSoAndWaits() async {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        try? await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try? await model.createAccount(name: "Ari", handle: "poopalz_ari")
        await fake.setOffline(true)
        model.open(URL(string: "https://poopalz.com/p/oren4242")!)
        for _ in 0..<100 where model.stepError == nil { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(model.stepError != nil)
        #expect(model.pendingInvite == "oren4242")
    }

    @Test func theProfileChanges() async throws {
        let model = model()
        await join(model)
        try await model.updateProfile(name: "Ariel", handle: "new_handle")
        #expect(model.displayName == "Ariel")
        #expect(model.account?.handle == "new_handle")
        #expect(model.isSignedIn)
    }

    @Test func countsStopWhenTurnedOff() async throws {
        let fake = FakePoopalzService()
        let model = model(fake)
        await join(model)
        _ = await model.drop(.goodOl, to: .all)
        try await wait { await fake.counted.sorted { $0.rawValue < $1.rawValue } == [.dropLogged, .signupDone] }
        model.telemetry.isOn = false
        _ = await model.drop(.goodOl, to: .all)
        try await Task.sleep(for: .milliseconds(100))
        #expect(await fake.counted.count == 2)
        #expect(!self.model(fake).telemetry.isOn)
    }

    private func wait(_ done: @MainActor () async -> Bool) async throws {
        for _ in 0..<200 {
            if await done() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("waited two seconds")
    }

    @Test func aDropLogsPrivatelyAndTellsPals() async {
        let model = model()
        await join(model)
        let result = await model.drop(.goodOl, to: .all)
        #expect(result.outcome == .sent(recipients: 3))
        #expect(model.log.count == 1)
        #expect(model.log.entries[0].dropID != nil)
        #expect(model.feed.first?.mine == true)
    }

    @Test func offlineDropsStillLog() async {
        let fake = FakePoopalzService()
        let model = model(fake)
        await join(model)
        await fake.setOffline(true)
        let result = await model.drop(.watery, to: .all)
        #expect(result.outcome == .queued)
        #expect(model.log.count == 1)
        #expect(model.outbox.count == 1)
    }

    @Test func theOutboxSendsOnceWhenBackOnline() async {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        await fake.setOffline(true)
        let result = await model.drop(.goodOl, to: .all)
        #expect(result.outcome == .queued)
        await model.flushOutbox(force: true)
        #expect(model.outbox.count == 1)
        await fake.setOffline(false)
        await model.flushOutbox(force: true)
        await model.flushOutbox(force: true)
        #expect(model.outbox.isEmpty)
        #expect(await fake.dropsMade == 1)
        #expect(model.log.entries[0].dropID != nil)
        #expect(model.feed.first?.mine == true)
    }

    @Test func aFailedSendIsRetriedWithTheSameKey() async {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        await fake.setFailNextDrops(1)
        #expect(await model.drop(.giant, to: .all).outcome == .queued)
        let key = model.outbox.items.first?.id
        #expect(key != nil)
        await model.flushOutbox(force: true)
        #expect(model.outbox.isEmpty)
        #expect(await fake.dropsMade == 1)
    }

    @Test func theOutboxSurvivesARelaunch() async {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        await fake.setOffline(true)
        _ = await model.drop(.coffee, to: .pals(["pal-ethan"]))
        let relaunched = self.model(fake)
        #expect(relaunched.outbox.items.map(\.audience) == [.pals(["pal-ethan"])])
        await fake.setOffline(false)
        await relaunched.flushOutbox(force: true)
        #expect(relaunched.outbox.isEmpty)
    }

    @Test func anAccountGoneFromTheServerAsksYouToSignIn() async {
        let first = model()
        await join(first)
        await first.refreshPals()
        let relaunched = model(FakePoopalzService())
        #expect(relaunched.isOnboarded)
        await relaunched.refreshFeed()
        #expect(!relaunched.isOnboarded)
        #expect(relaunched.step == .signIn)
        #expect(relaunched.account == nil)
        #expect(relaunched.pals.isEmpty)
    }

    @Test func aNewAccountStartsWithoutTheGoneOnesPals() async throws {
        // As an earlier build left it: an account with no sign-in, and its pals.
        let old = Account(id: "old", name: "Ari", handle: "ari-hth", inviteCode: "k3x9qa2m")
        defaults.set(try JSONEncoder.poopalz.encode(old), forKey: "poopalz.account")
        defaults.set(try JSONEncoder.poopalz.encode([Pal(id: "pal-ethan", name: "Ethan")]), forKey: "poopalz.pals")
        let model = model(FakePoopalzService())
        #expect(model.pals.count == 1)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        #expect(model.step == .profile)
        #expect(model.account == nil)
        #expect(model.pals.isEmpty)
        try await model.createAccount(name: "Ari", handle: "poopalz_ari")
        #expect(model.step == .whoInvited)
        #expect(model.pals.isEmpty)
    }

    @Test func deletingTheAccountEmptiesTheOutbox() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        await fake.setOffline(true)
        _ = await model.drop(.coffee, to: .all)
        await fake.setOffline(false)
        await fake.setFailNextDrops(0)
        try await model.deleteAccount()
        #expect(model.outbox.isEmpty)
    }

    @Test func detailsStayOnThePhone() async {
        let model = model()
        await join(model)
        let result = await model.drop(.baby, to: .all)
        model.addDetails(to: result.entry, bristol: .two, notices: [.blood])
        #expect(model.log.entries[0].bristol == .two)
        #expect(model.redFlags == [.noticed(.blood)])
        // A fresh model reads the same log back from disk.
        let again = self.model()
        #expect(again.log.entries[0].notices == [.blood])
    }

    /// Siri and Shortcuts offer every kind on the wheel, by its own name.
    @Test func siriKnowsEveryKind() {
        #expect(PooKind.allCases.map(\.rawValue) == PooType.allCases.map(\.rawValue))
        #expect(PooKind.caseDisplayRepresentations.count == PooKind.allCases.count)
    }

    @Test func loggingPrivatelyTellsNobody() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        let before = try await fake.feed(before: nil, limit: 50).items.count
        model.logPrivately(.perfect)
        #expect(model.log.entries.map(\.type) == [.perfect])
        #expect(model.outbox.isEmpty)
        #expect(try await fake.feed(before: nil, limit: 50).items.count == before)
    }

    @Test func palsAddByCodeOrLinkAndRemove() async throws {
        let model = model()
        await join(model)
        await model.refreshPals()
        #expect(model.pals.count == 3)
        let oren = try await model.addPal(code: "https://poopalz.com/p/OREN4242")
        #expect(oren.name == "Oren")
        #expect(model.pals.count == 4)
        try await model.mute(oren, true)
        await model.refreshPals()
        #expect(model.pals.filter { $0.muted == true }.map(\.name) == ["Oren"])
        try await model.removePal(oren)
        #expect(model.pals.count == 3)
        await #expect(throws: PoopalzServiceError.self) { _ = try await model.addPal(code: "nope nope") }
    }

    /// The widget only picks. Nothing is logged or sent until you send it.
    @Test func theWidgetPicksAKindAndSendsNothing() async {
        let model = model()
        await join(model)
        model.tab = .me
        model.open(QuickDrop.url(.coffee))
        #expect(model.tab == .wheel)
        #expect(model.quickPick == .coffee)
        #expect(model.log.entries.isEmpty)
        model.quickPick = nil
        model.open(QuickDrop.url())
        #expect(model.quickPick == nil)
        #expect(model.pendingInvite == nil)
    }

    /// A sheet you leave by turning the page stays closed when you come back. Setting the same tab again leaves it open.
    @Test func aSheetBelongsToTheVisitItWasOpenedOn() {
        let model = model()
        @MainActor final class Kept { var opened: Int? }
        let kept = Kept()
        let sheet = model.sheet(Binding(get: { kept.opened }, set: { kept.opened = $0 }))
        #expect(!sheet.wrappedValue)
        model.tab = .me
        sheet.wrappedValue = true
        #expect(sheet.wrappedValue)
        model.tab = .me
        #expect(sheet.wrappedValue)
        model.tab = .wheel
        #expect(!sheet.wrappedValue)
        model.tab = .me
        #expect(!sheet.wrappedValue)
        sheet.wrappedValue = true
        sheet.wrappedValue = false
        #expect(kept.opened == nil)
    }

    @Test func anInviteLinkWaitsForYes() async {
        let model = model()
        await join(model)
        model.open(URL(string: "https://poopalz.com/p/oren4242")!)
        #expect(model.pendingInvite == "oren4242")
        #expect(model.tab == .pals)
        model.pendingInvite = nil
        model.open(URL(string: "https://example.com/p/oren4242")!)
        #expect(model.pendingInvite == nil)
    }

    @Test func oneReactionEachAndTapAgainToTakeItOff() async throws {
        let model = model()
        await join(model)
        await model.refreshFeed()
        let item = try #require(model.feed.first { $0.id == "d3" })
        try await model.react(to: item, with: .fire)
        try await model.react(to: item, with: .clap)
        #expect(model.feed.first { $0.id == "d3" }?.reactions.map(\.emoji) == ["👏"])
        try await model.react(to: item, with: .clap)
        #expect(model.feed.first { $0.id == "d3" }?.reactions.isEmpty == true)
    }

    @Test func aPushTapOpensItsDrop() {
        let model = model()
        model.open(push: PushRoute(userInfo: ["kind": "reaction", "dropId": "d2", "emoji": "🙌"])!)
        #expect(model.tab == .feed)
        #expect(model.focusedDrop == "d2")
    }

    @Test func deletingTheAccountWipesThePhone() async throws {
        let model = model()
        await join(model)
        _ = await model.drop(.goodOl, to: .all)
        try await model.deleteAccount()
        #expect(!model.isOnboarded)
        #expect(model.step == .hello)
        #expect(model.account == nil)
        #expect(model.log.count == 0)
        #expect(model.pals.isEmpty)
    }

    @Test func aSecondPersonOnThePhoneStartsTheirOwnLog() async throws {
        let sam = Account(id: "u-sam", name: "Sam", handle: "sam_s", inviteCode: "code1234", signIns: ["apple"])
        let model = model()
        await join(model)
        _ = await model.drop(.goodOl, to: .all)
        let first = try #require(model.account?.id)
        await model.signOut()
        #expect(model.log.count == 1, "Signing out keeps the log")
        let second = self.model(FakePoopalzService(seed: .crowd(), account: sam))
        try await second.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        #expect(second.log.count == 0)
        let shelf = GutLogFile(url: dir.appendingPathComponent("log.json")).shelf(for: first)
        #expect(try shelf.load().count == 1)
    }

    /// Someone signs in on this phone as `id`, on a service of their own.
    private func signIn(as id: String) async throws -> AppModel {
        let model = model(FakePoopalzService(seed: .crowd(), account: Account(id: id, name: id, handle: id, inviteCode: "code\(id)", signIns: ["apple"])))
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        return model
    }

    /// Ari logs three, then a guest signs in, logs one and deletes their account.
    private func aGuestCameAndWent() async throws {
        let ari = try await signIn(as: "ari")
        for _ in 0..<3 { _ = await ari.drop(.goodOl, to: .all) }
        await ari.signOut()
        let guest = try await signIn(as: "guest")
        #expect(guest.log.count == 0)
        _ = await guest.drop(.goodOl, to: .all)
        try await guest.deleteAccount()
    }

    @Test func aLogComesBackAfterAGuestDeletesTheirAccount() async throws {
        try await aGuestCameAndWent()
        let ari = try await signIn(as: "ari")
        #expect(ari.log.count == 3)
        ari.deleteLog()
        await ari.signOut()
        let again = try await signIn(as: "ari")
        #expect(again.log.count == 0, "What you delete stays deleted")
    }

    @Test func aLogOutlastsEveryoneElseOnThePhone() async throws {
        try await aGuestCameAndWent()
        await (try await signIn(as: "ari")).signOut()
        let next = try await signIn(as: "next")
        #expect(next.log.count == 0)
        await next.signOut()
        let ari = try await signIn(as: "ari")
        #expect(ari.log.count == 3)
        try await ari.deleteAccount()
        #expect(try await signIn(as: "ari").log.count == 0, "Deleting the account leaves no copy behind")
    }

    /// Builds up to 27 left the log on its shelf and called the phone's empty one theirs.
    @Test func aLogAnOlderBuildLeftOnItsShelfComesBack() async throws {
        let ari = try await signIn(as: "ari")
        _ = await ari.drop(.goodOl, to: .all)
        let file = GutLogFile(url: dir.appendingPathComponent("log.json"))
        try file.shelf(for: "ari").save(ari.log)
        try file.save(GutLog())
        let updated = model(FakePoopalzService(seed: .crowd(), account: ari.account))
        await updated.syncLog()
        #expect(updated.log.count == 1)
    }

    @Test func theLogIsBackedUpAndClearedOnEveryPhone() async {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        _ = await model.drop(.goodOl, to: .all)
        await model.syncLog()
        #expect(model.backup.status == .saved)
        #expect(await fake.lockedLog != nil)
        model.deleteLog()
        #expect(model.log.deleted?.count == 1)
    }

    @Test func deletingTheLogKeepsTheAccount() async {
        let model = model()
        await join(model)
        _ = await model.drop(.goodOl, to: .all)
        model.deleteLog()
        #expect(model.log.count == 0)
        #expect(model.account != nil)
    }

    @Test func theWheelPicksTheSegmentUnderThePointer() {
        #expect(PooWheel.index(for: 0) == 0)
        #expect(PooWheel.index(for: -PooWheel.segment) == 1)
        #expect(PooWheel.index(for: PooWheel.segment) == 12)
        #expect(PooWheel.index(for: -PooWheel.segment * 13) == 0)
        #expect(PooWheel.index(for: -PooWheel.segment * 0.4) == 0)
    }

    @Test func apnsEnvironmentIsSandboxInDebug() {
        #if DEBUG
        #expect(AppConfig.apnsEnvironment == "sandbox")
        #else
        #expect(AppConfig.apnsEnvironment == "production")
        #endif
    }

    @Test func thePDFRenders() {
        var log = GutLog()
        for day in 0..<80 { log.add(GutLogEntry(type: .goodOl, at: Date().addingTimeInterval(-Double(day) * 86_400), bristol: .four)) }
        let data = LogDocuments.pdfData(log: log, name: "Ari")
        #expect(data.starts(with: Data("%PDF".utf8)))
    }
}
