import Foundation
import os
import OuroIdeas
import PencilKit
import SwiftUI
import Testing
@testable import Poopalz
import PoopalzCore

@MainActor
struct AppModelTests {
    let defaults: UserDefaults
    let dir: URL
    /// Holds up everything the app does with a log's file while it's shut, so a test can be sure of what happens meanwhile.
    private let logFiles = Gate()

    @MainActor private final class Gate {
        private var isShut = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func shut() { isShut = true }
        func open() {
            isShut = false
            for one in waiting { one.resume() }
            waiting = []
        }
        func pass() async { if isShut { await withCheckedContinuation { waiting.append($0) } } }
    }

    init() {
        let suite = "poopalz.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    }

    func model(_ fake: FakePoopalzService = FakePoopalzService(seed: .crowd())) -> AppModel {
        AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, beforeLogFile: logFiles.pass)
    }

    /// What one person was writing never shows to the next one on this phone, and each opens the board with their own code.
    @Test func everybodyHasTheirOwnIdeaBoard() async throws {
        let opened = OSAllocatedUnfairLock(initialState: [String]())
        let boards = IdeaBoards { code in
            opened.withLock { $0.append(code) }
            return PretendIdeas(offline: false).store
        }
        let fake = FakePoopalzService(seed: .crowd())
        let model = AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, ideaBoards: boards)
        #expect(model.ideas == nil)
        await join(model)
        let him = try await fake.me()
        let ari = try #require(him.ideasCode), mine = try #require(model.ideas)
        #expect(opened.withLock { $0 } == [ari])
        mine.draft = "a poo with a hat"
        // Looking again at the same account keeps what you were writing.
        try await model.updateProfile(name: "Ari M", handle: "poopalz_ari")
        #expect(model.ideas === mine)
        await model.signOut()
        #expect(model.ideas == nil)

        let theirs = String(repeating: "b", count: 64)
        await fake.setAccount(Account(id: "someone-else", name: "Nina", handle: "nina_p", inviteCode: "x", signIns: ["apple"], ideasCode: theirs))
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        #expect(model.account?.id == "someone-else")
        #expect(opened.withLock { $0 } == [ari, theirs])
        #expect(model.ideas?.draft == "")
    }

    /// The code is never in the saved account, so opening the app asks for it. So does the first build with a board in it.
    @Test func openingTheAppBringsTheIdeaBoard() async throws {
        let fake = FakePoopalzService(seed: .crowd()), before = model(fake)
        await join(before)
        #expect(before.account?.ideasCode != nil)
        let saved = try #require(defaults.data(forKey: "poopalz.account"))
        #expect(!String(decoding: saved, as: UTF8.self).contains("ideasCode"))
        let model = AppModel(api: fake, tokens: MemoryTokenStore("t"), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, ideaBoards: .pretend())
        #expect(model.isSignedIn)
        #expect(model.ideas == nil)
        await model.findIdeas()
        #expect(model.ideas != nil)
    }

    /// You deleted your account on another phone while this one had the board open. What you send here must not go up.
    @Test func nothingGoesUpOnceTheAccountIsGone() async throws {
        let sent = OSAllocatedUnfairLock(initialState: 0)
        let boards = IdeaBoards { _ in
            var store = PretendIdeas(offline: false).store
            store.send = { draft in sent.withLock { $0 += 1 }; return IdeasMine(id: draft.id, words: draft.words) }
            return store
        }
        let fake = FakePoopalzService(seed: .crowd())
        let model = AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, ideaBoards: boards)
        await join(model)
        let ideas = try #require(model.ideas)
        ideas.draft = "a poo with a hat"
        await ideas.send()
        #expect(sent.withLock { $0 } == 1)
        await fake.deleteElsewhere(try #require(model.account?.id))
        ideas.draft = "a poo with a scarf"
        await ideas.send()
        #expect(sent.withLock { $0 } == 1)
        #expect(model.account == nil)
        #expect(model.ideas == nil)
    }

    /// A tap on its news turns to Me, which opens the board. Turning away first means you no longer want it.
    @Test func newsFromTheIdeaBoardOpensIt() async throws {
        let model = model(FakePoopalzService(seed: .crowd()))
        await join(model)
        model.open(push: PushRoute(kind: .ideas, dropID: nil))
        #expect(model.tab == .me)
        #expect(model.ideasAsked)
        model.tab = .feed
        #expect(!model.ideasAsked)
        model.open(push: PushRoute(kind: .ideas, dropID: nil))
        model.wentAway()
        #expect(!model.ideasAsked)
        // An old one tapped after signing out isn't for whoever signs in next.
        await model.signOut()
        model.open(push: PushRoute(kind: .ideas, dropID: nil))
        #expect(!model.ideasAsked)
    }

    /// What's in opens where it is, with your words there until you leave. A place only a newer Poopalz has isn't offered.
    @Test func anIdeaThatIsInOpensWhereItIs() async throws {
        let boards = IdeaBoards { _ in
            var store = PretendIdeas(offline: false).store
            store.load = {
                IdeasPage(yours: [IdeasMine(id: "hat", words: "a little hat", state: .in, spot: "wheel", unseen: true),
                                  IdeasMine(id: "boat", words: "a boat", state: .in, spot: "a.newer.place")],
                          others: [IdeasOther(id: "sail", words: "a sail", place: .in, spot: "a.newer.place"), IdeasOther(id: "tash", words: "a tash", place: .in, spot: "wheel")],
                          new: IdeasNew(id: "sail", spot: "a.newer.place", name: "the sail"))
            }
            return store
        }
        let model = AppModel(api: FakePoopalzService(seed: .crowd()), tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, ideaBoards: boards)
        await join(model)
        let ideas = try #require(model.ideas)
        #expect(!model.hasIdea(at: .wheel))
        await ideas.refresh()
        #expect(["hat", "boat", "sail", "tash"].filter(ideas.canShow) == ["hat", "tash"])
        #expect(ideas.page?.new == nil)
        #expect(!model.hasIdea(at: .wheel))
        model.tab = .me
        #expect(await ideas.open() == false)
        #expect(model.tab == .wheel)
        #expect(ideas.landing?.words == "a little hat")
        #expect(model.hasIdea(at: .wheel))
        // Folding puts the new page up before the old one goes, so your words stay. Leaving takes them down.
        model.captionAppeared()
        model.captionAppeared()
        model.captionDisappeared(from: .wheel)
        try await Task.sleep(for: .seconds(1.5))
        #expect(model.hasIdea(at: .wheel))
        model.captionDisappeared(from: .wheel)
        for _ in 0..<100 where model.hasIdea(at: .wheel) { try await Task.sleep(for: .milliseconds(100)) }
        #expect(!model.hasIdea(at: .wheel))
        // Somebody else's is only a way there. It isn't yours to frame.
        model.tab = .me
        await ideas.show("tash")
        #expect(model.tab == .wheel)
        #expect(ideas.landing == nil)
    }

    @Test func nothingYouWriteIsLookedUpBeforeYouSendIt() {
        #expect(IdeaBoards.service("rehearsal", at: URL(string: "http://127.0.0.1:9")!).store(String(repeating: "a", count: 64)).find == nil)
    }

    /// Until our server has said which board is yours, there's no row.
    @Test func noCodeMeansNoIdeaBoard() async throws {
        let fake = FakePoopalzService(account: Account(id: "a", name: "Ari", handle: "ari_g", inviteCode: "x", signIns: ["apple"]))
        let model = AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, ideaBoards: .pretend())
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        #expect(model.account != nil)
        #expect(model.ideas == nil)
    }

    /// iOS's side of notifications, remembering what it was asked.
    @MainActor final class Phone {
        var answered = false
        var says = true
        var asked = 0
        var registered = 0
        var openedSettings = 0
        var showedPooping = 0
        var lines: [PoopingLine] = []
        var bannersOff = false
        var failsToShow = false
        var takesForever = false
        /// While true, what `dropDown` says is kept back until `letGo`.
        var holds = false
        private(set) var held: [CheckedContinuation<Void, Never>] = []
        func letGo() {
            holds = false
            held.forEach { $0.resume() }
            held = []
        }
        var permission: PushPermission {
            PushPermission(status: { !self.answered ? .neverAsked : self.says ? .on : .off },
                           ask: { self.asked += 1; self.answered = true; return self.says },
                           register: { if self.answered && self.says { self.registered += 1 } },
                           openSettings: { self.openedSettings += 1 },
                           dropDown: {
                               if self.takesForever { try? await Task.sleep(for: .seconds(60)) }
                               let said: PushPermission.DropDown = !self.answered ? .neverAsked : !self.says ? .off : self.bannersOff ? .noBanners : .shows
                               if self.holds { await withCheckedContinuation { self.held.append($0) } }
                               return said
                           },
                           showPooping: {
                               guard !self.failsToShow else { return false }
                               self.showedPooping += 1
                               self.lines.append($0)
                               return true
                           })
        }
    }

    func model(_ fake: FakePoopalzService, _ phone: Phone) -> AppModel {
        AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, permission: phone.permission)
    }

    private func until(_ ready: () -> Bool) async {
        for _ in 0..<3_000 where !ready() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    /// A pal can join minutes after the invite, so the question can't wait for the end of first run.
    @Test func theFirstInviteAsksAboutNotificationsBeforeAnyoneCanJoin() async throws {
        let phone = Phone()
        let model = model(FakePoopalzService(), phone)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await model.createAccount(name: "Ari", handle: "poopalz_ari")
        #expect(model.pushAsk == nil)
        model.step = .duo
        model.inviteSent(try await model.invite(.init(name: "Nina", contact: "+15550100")))
        await until { model.pushAsk != nil }
        #expect(model.step == .duo)
        #expect(model.pushAsk == .joins("Nina"))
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
        #expect(link.pushAsk == .pals)
        link.wipeLocal()
        #expect(link.pushAsk == nil)
        await join(link)
        try await link.ask(handle: "ari")
        #expect(link.pushAsk == .pals)
    }

    @Test func joiningFromAnInviteLeavesTheQuestionToTheDuoPage() async throws {
        let model = model(FakePoopalzService(seed: .init(invites: FakePoopalzService.Seed.crowd().invites)), Phone())
        model.pendingInvite = "nina4242"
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
        // Left alone and closed, it's asked again. Answered, it isn't.
        model.pushAsk = nil
        await model.askForPushAfterDrop()
        #expect(model.pushAsk == .pals)
        model.skipNotifications()
        await model.askForPushAfterDrop()
        #expect(model.pushAsk == nil)
    }

    /// Whoever has pings off can see that and turn them on, wherever iOS keeps the switch.
    @Test func pingsThatAreOffSayHowToTurnThemOn() async throws {
        let phone = Phone()
        let model = model(FakePoopalzService(), phone)
        await join(model)
        await until { model.pings != nil }
        #expect(model.pings == .neverAsked)
        phone.says = false
        await model.turnOnPings()
        #expect(phone.asked == 1)
        #expect(model.pings == .off)
        await model.turnOnPings()
        #expect((phone.asked, phone.openedSettings) == (1, 1))
        // They turned them on in Settings and came back.
        phone.says = true
        await model.registerForPushIfAllowed()
        #expect(model.pings == .on)
        #expect(phone.registered == 1)
        model.wipeLocal()
        #expect(model.pings == nil)
    }

    @Test func aPhoneThatCouldntRegisterSaysSoUntilItCan() async throws {
        let phone = Phone()
        phone.answered = true
        let fake = FakePoopalzService()
        let model = model(fake, phone)
        await join(model)
        await until { model.pings == .on }
        // No signal is nobody's fault.
        model.didFailToRegister(URLError(.notConnectedToInternet))
        await fake.setOffline(true)
        await model.didRegister(deviceToken: Data([1]))
        try await Task.sleep(for: .milliseconds(50))
        #expect(model.pings == .on)
        model.didFailToRegister(NSError(domain: NSCocoaErrorDomain, code: 3000))
        await until { model.pings == .broken }
        #expect(model.pings == .broken)
        let before = phone.registered
        await model.turnOnPings()
        #expect(phone.registered == before + 1)
        await fake.setOffline(false)
        await model.didRegister(deviceToken: Data([1]))
        #expect(model.pings == .on)
        #expect(Pings.broken.event(environment: "production")?.rawValue == "pings_broken")
        #expect(Pings.broken.event(environment: "sandbox") == nil)
    }

    @Test func pingsAreCountedOnceADay() async throws {
        let phone = Phone()
        (phone.answered, phone.says) = (true, false)
        let fake = FakePoopalzService()
        let off = ProductEvent(rawValue: "pings_off")
        var today = Date.now
        let model = AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, permission: phone.permission, now: { today })
        await join(model)
        for _ in 0..<3 { await model.registerForPushIfAllowed() }
        try await wait { await fake.counted.contains(off) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(await fake.counted.count { $0 == off } == 1)
        // Allowed is counted once this phone has registered, not each time the app opens.
        phone.says = true
        await model.registerForPushIfAllowed()
        #expect(model.pings == .on)
        try await Task.sleep(for: .milliseconds(50))
        #expect(await !fake.counted.contains(ProductEvent(rawValue: "pings_on")))
        await model.noteRegistered(true)
        try await wait { await fake.counted.contains(ProductEvent(rawValue: "pings_on")) }
        phone.says = false
        today += 86_400
        await model.registerForPushIfAllowed()
        try await wait { await fake.counted.count { $0 == off } == 2 }
    }

    /// The same words whoever can be pinged, so they never say who can't.
    @Test func whatTheSenderReadsIsOnlyThatItWasSent() async {
        let model = model()
        await join(model)
        #expect(model.words(for: .sent(recipients: 1), to: .all) == "Sent to 1 pal.")
        #expect(model.words(for: .sent(recipients: 2), to: .all) == "Sent to 2 pals.")
    }

    @Test func aReactionFromTheNotificationNeedsNoFeed() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        await model.react(toPushed: "d3", with: .joy)
        #expect(model.feed.first { $0.id == "d3" }?.reactions.map(\.emoji) == ["😂"])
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
        await until { !model.isCheckingPoopingOffer }
    }

    @Test func firstRunSignsInPicksAHandleAndOffersADuo() async throws {
        let model = model(FakePoopalzService())
        #expect(model.step == .hello)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        #expect(model.step == .profile)
        await #expect(throws: PoopalzServiceError.self) { try await model.createAccount(name: "Ari", handle: "ari") }
        #expect(model.step == .profile)
        try await model.createAccount(name: "Ari", handle: "turd_ferguson")
        #expect(model.step == .duo)
        #expect(model.account?.handle == "turd_ferguson")
        #expect(!model.isOnboarded)
        model.finishOnboarding()
        #expect(model.isOnboarded)
        #expect(self.model().isOnboarded)
    }

    /// The account was made and the phone never heard, so the server calls your own handle taken (#489).
    @Test func aHandleYouMayAlreadyHaveIsNotCalledTaken() async throws {
        let fake = FakePoopalzService()
        let model = model(fake)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        await fake.loseNextProfileAnswer()
        await fake.holdAnswers(true)
        let joining = Task { try await model.createAccount(name: "Ari", handle: "ari_m") }
        try await wait { await fake.heldCount > 0 }
        // Already so while the phone waits, as a check then isn't made again when the answer gets lost.
        #expect(await model.checkHandle("ari_m") == nil)
        await fake.holdAnswers(false)
        await #expect(throws: PoopalzServiceError.unreachable) { try await joining.value }
        #expect(await model.checkHandle("ari_mm")?.available == true)
        #expect(await model.checkHandle("ari_m") == nil)
        #expect(await model.checkHandle("nina") == HandleCheck(available: false, reason: "@nina is taken.", suggestion: "nina2"))
        #expect(model.step == .profile)
        await #expect(throws: PoopalzServiceError.self) { try await model.createAccount(name: "Ari", handle: "ari_m") }
        #expect(model.step == .signIn)
        #expect(model.stepError == "You already have an account. Sign in again to open it.")
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        #expect(model.account?.handle == "ari_m")
    }

    @Test func aHandleSomebodyElseHasIsCalledTakenOnceTheServerSaysSo() async throws {
        let fake = FakePoopalzService()
        let model = model(fake)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        await fake.setOffline(true)
        await #expect(throws: PoopalzServiceError.unreachable) { try await model.createAccount(name: "Ari", handle: "nina") }
        await fake.setOffline(false)
        #expect(await model.checkHandle("nina") == nil)
        await #expect(throws: PoopalzServiceError.self) { try await model.createAccount(name: "Ari", handle: "nina") }
        #expect(await model.checkHandle("nina")?.suggestion == "nina2")
        try await model.createAccount(name: "Ari", handle: "nina2")
        #expect(model.account?.handle == "nina2")
    }

    /// The same for a changed handle, also after the app was closed, when the phone still has the old one.
    @Test(arguments: [true, false]) func aNewHandleYouMayAlreadyHaveCanBeSavedAgain(_ reopened: Bool) async throws {
        let fake = FakePoopalzService()
        var model = model(fake)
        await join(model)
        await fake.loseNextProfileAnswer()
        await #expect(throws: PoopalzServiceError.unreachable) { try await model.updateProfile(name: "Ari", handle: "ari_m") }
        if reopened { model = self.model(fake) }
        #expect(model.account?.handle == "poopalz_ari")
        #expect(await model.checkHandle("ari_m") == nil)
        #expect(await model.checkHandle("nina")?.suggestion == "nina2")
        try await model.updateProfile(name: "Ari", handle: "ari_m")
        #expect(model.account?.handle == "ari_m")
    }

    /// Tests that close the app and open it again found the sign-in screen, or not, depending on how fast the Mac was (#387).
    @Test func thePretendServerKnowsYouWhenTheAppOpensAgain() async throws {
        let account = Account(id: "me-101", name: "Ari", handle: "poopalz_ari", inviteCode: "pal1", signIns: ["apple"])
        // What the app leaves on the phone when it closes.
        let left = UserDefaults(suiteName: "poopalz.fake")!
        left.removePersistentDomain(forName: "poopalz.fake")
        defer { left.removePersistentDomain(forName: "poopalz.fake") }
        left.set(try JSONEncoder.poopalz.encode(account), forKey: "poopalz.account")
        left.set(true, forKey: "poopalz.onboarded")
        left.set(Data(#"{"off":false,"version":1}"#.utf8), forKey: "poopalz.backup.me-101")
        let model = AppModel.live(config: AppConfig(
            apiBase: AppConfig.unnamedAPIBase, fakeAPI: true, seedPals: true, invited: false, seedInvites: false, seedLog: false,
            lostKey: false, skipOnboarding: true, reset: false, tab: nil, offline: false))
        await model.refreshPals()
        #expect(model.isOnboarded)
        #expect(model.account?.id == account.id)
        await model.syncLog()
        await until { model.backup.status == .saved }
        #expect(model.backup.status == .saved)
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
        model.open(URL(string: "https://poopalz.com/p/nina4242")!)
        try await wait { model.inviter?.name == "Nina" }
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await model.createAccount(name: "Ari", handle: "turd_ferguson")
        #expect(model.pals.map(\.name) == ["Nina"])
        #expect(model.pendingInvite == nil)
        #expect(model.step == .duo, "nobody asks who invited you when the invite came along")
        guard case .joined(let pal, _)? = model.feedEntries.first else { return #expect(Bool(false), "the feed should say Nina joined") }
        #expect(pal.name == "Nina")
    }

    @Test func anInviteOpenedOfflineSaysWhoSentItOnceTheNetworkIsBack() async throws {
        let fake = FakePoopalzService(seed: .init(invites: FakePoopalzService.Seed.crowd().invites))
        await fake.setOffline(true)
        let model = model(fake)
        model.open(URL(string: "https://poopalz.com/p/nina4242")!)
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.inviter == nil)
        await fake.setOffline(false)
        try await wait { model.inviter?.name == "Nina" }
    }

    /// Hide My Email, and nothing on the clipboard: the link in the text still works.
    @Test func someoneWhoLostTheirInviteCanTapItAgain() async throws {
        let model = model(FakePoopalzService(seed: .init(invites: FakePoopalzService.Seed.crowd().invites)))
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await model.createAccount(name: "Lee", handle: "lee_test")
        #expect(model.step == .duo)
        model.open(URL(string: "https://poopalz.com/p/nina4242")!)
        try await wait { !model.pals.isEmpty }
        #expect(model.pals.map(\.name) == ["Nina"])
        #expect(model.pendingInvite == nil)
    }

    @Test func anInviteOutlivesTheAppBeingClosed() async throws {
        let fake = FakePoopalzService(seed: .init(invites: FakePoopalzService.Seed.crowd().invites))
        model(fake).open(URL(string: "https://poopalz.com/p/nina4242")!)
        let relaunched = model(fake)
        await relaunched.resumeInvite()
        #expect(relaunched.inviter?.name == "Nina")
        try await relaunched.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await relaunched.createAccount(name: "Ari", handle: "turd_ferguson")
        #expect(relaunched.pals.map(\.name) == ["Nina"])
        #expect(relaunched.step == .duo)
        #expect(model(fake).pendingInvite == nil)
    }

    @Test func aPastedInviteCountsOnlyWithAPalBehindIt() async throws {
        let model = model(FakePoopalzService(seed: .init(invites: FakePoopalzService.Seed.crowd().invites)))
        #expect(await !model.claimInvite("groceries"))
        #expect(model.pendingInvite == nil)
        #expect(await model.claimInvite("https://poopalz.com/p/nina4242"))
        #expect(model.inviter?.name == "Nina")
        #expect(model.pendingInvite == "nina4242")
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
        #expect(model.invited[invite.code]?.contact == sam.contact)

        let second = try await model.invite(.init(name: "Kim", contact: "kim@example.com"))
        try await model.cancelInvite(second.code)
        #expect(model.invited.count == 1)

        await fake.palJoins(Pal(id: "pal-sam", name: "Sammy", handle: "sam"))
        await model.refreshPals()
        #expect(model.waiting.isEmpty)
        #expect(model.invited.isEmpty)
        #expect(model.justJoined?.name == "Sammy")
    }

    /// The server learns who a text went to only once it has gone, however long the phone is offline.
    @Test func whoATextWentToIsSaidOnceItsGone() async throws {
        let fake = FakePoopalzService()
        let model = model(fake)
        await join(model)
        let sent = try await model.invite(.init(name: "Sam", contact: "+1 555 201 0123", email: "sam@example.com"))
        let cancelled = try await model.invite(.init(name: "Kim", contact: "+1 555 201 0124"))
        await model.refreshPals()
        #expect(await fake.invitesSent.isEmpty)

        await fake.setOffline(true)
        try? await model.cancelInvite(cancelled.code)
        model.inviteSent(sent)
        await model.refreshPals()
        #expect(await fake.invitesSent.isEmpty)

        await fake.setOffline(false)
        await model.refreshPals()
        #expect(await fake.invitesSent == [sent.code: ["+15552010123", "sam@example.com"]])
        #expect(model.invited[sent.code]?.unsaid == nil)

        // Online, it's said as the text goes.
        let kim = try await model.invite(.init(name: "Kim", contact: "+1 555 201 0125"))
        model.inviteSent(kim)
        await until { model.invited[kim.code]?.unsaid == nil }
        #expect(await fake.invitesSent[kim.code] == ["+15552010125", nil])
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
        try await model.ask(handle: "theot", person: .init(name: "Theo", contact: "+15550101"))
        await model.refreshPals()
        #expect(model.inviteList.contains { $0.id == "noa1" && $0.status == .here })
        #expect(model.inviteList.contains { $0.id == "@theot" && $0.status == .here && $0.invite == nil })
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
        #expect(try await model.addPal(byAny: "nina4242")?.name == "Nina")
        #expect(try await model.addPal(byAny: "theot") == nil, "Theo has to say yes")
        #expect(try await model.addPal(byAny: "@DanaFlush")?.name == "Dana", "Dana had already asked")
        #expect(model.pals.map(\.name).sorted() == ["Dana", "Nina"])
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
    }

    /// Ari, 27 December 2026: "keep it default on and surface during sign up".
    @Test func palsCanFindYouUnlessYouTurnItOffWhileJoining() async throws {
        let model = model()
        await join(model)
        #expect(model.account?.findable == true)
        try await model.setFindable(false)
        #expect(model.account?.findable == false)

        let quiet = self.model()
        try await quiet.sendSignInCode(to: "+15552010123")
        try await quiet.signIn(code: FakePoopalzService.code)
        #expect(quiet.foundBy == ["phone"])
        try await quiet.createAccount(name: "Sam", handle: "sam_s", findable: false)
        #expect(quiet.account?.findable == false)
    }

    /// The account can be made with "Let pals find me" still off, and turning it on can fail too.
    @Test func beingFoundIsAskedForUntilItsOn() async throws {
        let fake = FakePoopalzService()
        let model = model(fake)
        await fake.setFailNextFindable(3)
        await join(model)
        await model.flushOutbox(force: true)
        await model.flushOutbox(force: true)
        await model.flushOutbox(force: true)
        #expect(model.account?.findable == true)
    }

    /// Until it's on, the switch says so, and off is one tap away. Off that fails is what's tried again, never on.
    @Test func whatYouLeftOnCanBeTurnedOffBeforeItWorks() async throws {
        let fake = FakePoopalzService()
        let first = model(fake)
        await fake.setFailNextFindable(100)
        await join(first)
        await first.flushOutbox(force: true)
        // The app was closed and opened again.
        let second = model(fake)
        #expect(second.showsFindable)
        await #expect(throws: PoopalzServiceError.self) { try await second.setFindable(true) }
        #expect(second.findableToSend == true, "a tap that fails gives up on it")
        await #expect(throws: PoopalzServiceError.self) { try await second.setFindable(false) }
        #expect(second.showsFindable, "it says off before the server does")
        await fake.setFailNextFindable(0)
        let third = model(fake)
        await third.flushOutbox(force: true)
        #expect(try await fake.me().findable == false, "it was turned on after you chose off")
        #expect(!third.showsFindable)
    }

    @Test func offThatFailsIsTriedAgain() async throws {
        let fake = FakePoopalzService()
        let model = model(fake)
        await join(model)
        await fake.setFailNextFindable(1)
        await #expect(throws: PoopalzServiceError.self) { try await model.setFindable(false) }
        #expect(model.showsFindable)
        await model.flushOutbox(force: true)
        #expect(try await fake.me().findable == false)
        #expect(!model.showsFindable)
    }

    @Test func turningItOffGoesAfterATryOnItsWay() async throws {
        let fake = FakePoopalzService()
        let model = model(fake)
        await fake.setFailNextFindable(1)
        await fake.holdNextFindable()
        await join(model)
        try await wait { await fake.heldCount == 1 }
        let off = Task { try await model.setFindable(false) }
        try await wait { model.findableToSend == false }
        await fake.answerOne()
        try await off.value
        #expect(try await fake.me().findable == false)
        #expect(model.account?.findable == false)
    }

    /// Whoever signs in next on this phone doesn't get what you chose.
    @Test func whatYouChooseIsNotSentOnceYouSignOut() async throws {
        let fake = FakePoopalzService()
        let model = model(fake)
        await fake.setFailNextFindable(1)
        await fake.holdNextFindable()
        await join(model)
        try await wait { await fake.heldCount == 1 }
        let off = Task { try await model.setFindable(false) }
        try await wait { model.findableToSend == false }
        await model.signOut()
        await fake.answerOne()
        try await off.value
        #expect(try await fake.me().findable == true, "it was sent after you signed out")
    }

    @Test func aBlockedPalLeavesTheFeed() async throws {
        let model = model()
        await join(model)
        await model.refreshPals()
        await model.refreshFeed()
        let felix = try #require(model.pals.first { $0.name == "Felix" })
        try await model.block(felix, report: true)
        #expect(!model.pals.contains(felix))
        #expect(!model.feed.contains { $0.from.id == felix.id })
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

    /// Signing up uses one key all the way, so the API sees one phone.
    @Test func onlyTheNextPersonGetsANewKey() async {
        let model = model()
        var startedOver = 0
        model.realApp = RealApp(prepare: {}, startOver: { startedOver += 1 })
        await join(model)
        #expect(startedOver == 0)
        await model.signOut()
        #expect(startedOver == 1)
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
        model.open(URL(string: "https://poopalz.com/p/nina4242")!)
        for _ in 0..<100 where model.stepError == nil { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(model.stepError != nil)
        #expect(model.pendingInvite == "nina4242")
    }

    @Test func theProfileChanges() async throws {
        let model = model()
        await join(model)
        try await model.updateProfile(name: "Ariel", handle: "new_handle")
        #expect(model.displayName == "Ariel")
        #expect(model.account?.handle == "new_handle")
        #expect(model.isSignedIn)
    }

    @Test func countsAVisitOnceAndOnlyWhenItsOn() async throws {
        let fake = FakePoopalzService()
        let model = model(fake)
        await join(model)
        for _ in 0..<3 { model.opened() }
        try await wait { await fake.counted.contains(.opened) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(await fake.counted.count { $0 == .opened } == 1)
    }

    @Test func countsStopWhenTurnedOff() async throws {
        let fake = FakePoopalzService()
        let phone = Phone()
        phone.answered = true
        let model = model(fake, phone)
        await join(model)
        _ = await model.drop(.goodOl, to: .all)
        try await wait { await fake.counted.sorted { $0.rawValue < $1.rawValue } == [.dropLogged, ProductEvent(rawValue: "first_app"), .opened, .signupDone] }
        model.telemetry.isOn = false
        _ = await model.drop(.goodOl, to: .all)
        try await Task.sleep(for: .milliseconds(100))
        #expect(await fake.counted.count == 4)
        #expect(!self.model(fake).telemetry.isOn)
    }

    @Test func aLostLineIsCountedOnceThereIsOneAgain() async throws {
        let fake = FakePoopalzService()
        let model = model(fake)
        await join(model)
        await fake.setOffline(true)
        model.telemetry.count(.neverGotBack)
        try await Task.sleep(for: .milliseconds(100))
        await fake.setOffline(false)
        model.telemetry.used(.app)
        try await wait { await fake.counted.contains(.neverGotBack) }
        model.telemetry.used(.app)
        try await Task.sleep(for: .milliseconds(50))
        #expect(await fake.counted.count { $0 == .neverGotBack } == 1)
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

    /// From the tap until your pals have it, so locking the phone halfway or losing the signal can't stop it.
    @Test func iOSHasADropUntilItHasGone() async {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        var given: [[OutboxDrop]] = []
        model.handOver = { given.append($0) }
        _ = await model.drop(.goodOl, to: .all)
        #expect(given.map(\.count) == [1, 0])
        await fake.setOffline(true)
        _ = await model.drop(.coffee, to: .all)
        #expect(given.last?.map(\.id) == model.outbox.items.map(\.id))
        #expect(given.last?.count == 1)
        await model.signOut()
        #expect(given.last?.isEmpty == true)
    }

    @Test func iOSsCopyChangesOnlyWithWhatYourPalsWouldGet() {
        var drop = OutboxDrop(id: "c1", type: .warning, audience: .all, at: Date(timeIntervalSince1970: 1_800_000_000))
        let label = IPhoneSends.label(drop)
        (drop.attempts, drop.nextAttempt) = (3, .now)
        #expect(IPhoneSends.label(drop) == label)
        drop.type = .stanky
        #expect(IPhoneSends.label(drop) != label)
    }

    /// The real thing: iOS sends it with a session of its own, and says so.
    @Test func iOSSendsWhatItWasGiven() async throws {
        let server = try await OneAnswer()
        var heard = 0
        let sends = IPhoneSends(name: "test-\(UUID().uuidString)", request: { drop in
            var request = URLRequest(url: server.url)
            (request.httpMethod, request.httpBody) = ("POST", Data(drop.id.utf8))
            return request
        }, answered: { _, _ in heard += 1 })
        var drop = OutboxDrop(id: "c1", type: .coffee, audience: .all, at: .now)
        // Late enough that neither has gone when one is taken back.
        (drop.attempts, drop.nextAttempt) = (1, .now + 10)
        var gone = drop
        gone.id = "c2"
        sends.keep([gone])
        await sends.settled()
        sends.keep([drop])
        for _ in 0..<600 where heard == 0 { try await Task.sleep(for: .milliseconds(100)) }
        try await Task.sleep(for: .seconds(5))
        #expect(heard == 1)
        #expect(await server.bodies == ["c1"])
    }

    /// Given two, iOS picks which goes first. If it won't wake the app for the second, both going matters more.
    @Test(arguments: [true, false]) func iOSHasOnlyTheOneThatWaitedLongestIfItWakesTheApp(_ wakes: Bool) async throws {
        let server = try await OneAnswer()
        let waiting = ["first", "second"].map { id in
            var drop = OutboxDrop(id: id, type: .coffee, audience: .all, at: .now)
            (drop.attempts, drop.nextAttempt) = (1, .now)
            return drop
        }
        let expected = wakes ? ["first"] : ["first", "second"]
        var heard = 0
        let sends = IPhoneSends(name: "test-\(UUID().uuidString)", request: { drop in
            var request = URLRequest(url: server.url)
            (request.httpMethod, request.httpBody) = ("POST", Data(drop.id.utf8))
            return request
        }, wakes: { wakes }, answered: { _, _ in heard += 1 })
        sends.keep(waiting)
        for _ in 0..<600 where heard < expected.count { try await Task.sleep(for: .milliseconds(100)) }
        try await Task.sleep(for: .seconds(3))
        #expect(await server.bodies.sorted() == expected)
    }

    @Test func iOSNeverSendsOneAsSomebodyElse() async throws {
        let server = try await OneAnswer()
        var (who, heard) = ("nora", 0)
        let sends = IPhoneSends(name: "test-\(UUID().uuidString)", request: { _ in
            var request = URLRequest(url: server.url)
            (request.httpMethod, request.httpBody) = ("POST", Data(who.utf8))
            return request
        }, answered: { _, _ in heard += 1 })
        var drop = OutboxDrop(id: "c1", type: .coffee, audience: .all, at: .now)
        (drop.attempts, drop.nextAttempt) = (1, .now)
        sends.keep([drop])
        who = "felix"
        for _ in 0..<600 where heard == 0 { try await Task.sleep(for: .milliseconds(100)) }
        #expect(await server.bodies == ["nora"])
        // Signed out straight after tapping.
        drop.id = "c2"
        sends.keep([drop])
        sends.keep([])
        await sends.settled()
        try await Task.sleep(for: .seconds(3))
        #expect(await server.bodies == ["nora"])
    }

    /// iOS got it there, then the signal went again before the app could ask.
    @Test func whatIOSSentIsDoneWithEvenOffline() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        var clock = Date()
        let model = AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, now: { clock })
        await join(model)
        await fake.setOffline(true)
        _ = await model.drop(.goodOl, to: .all)
        let waiting = try #require(model.outbox.items.first)
        let answer = try JSONEncoder.poopalz.encode(["drop": Drop(id: "d-ios", type: waiting.type, at: waiting.at)])
        await model.iPhoneSent("some other drop", answer: answer)
        #expect(model.outbox.count == 1)
        #expect(model.offline)
        await model.iPhoneSent(IPhoneSends.label(waiting), answer: answer)
        #expect(model.outbox.isEmpty)
        #expect(!model.offline)
        #expect(model.log.entries[0].dropID == "d-ios")
        clock += 25 * 3600
        await model.flushOutbox(force: true)
        #expect(model.tooOld == 0)
    }

    /// iOS got it there while the app's own first try was still open, and then that try failed.
    @Test func whatIOSSentCountsWhileTheFirstTryIsStillOpen() async throws {
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        var copies: [OutboxDrop] = []
        model.handOver = { copies = $0 }
        await fake.setFailNextDrops(1)
        await fake.holdAnswers(true)
        let dropping = Task { await model.drop(.coffee, to: .all) }
        try await wait { await fake.heldCount == 1 }
        let copy = try #require(copies.first)
        await model.iPhoneSent(IPhoneSends.label(copy), answer: try JSONEncoder.poopalz.encode(["drop": Drop(id: "d-ios", type: copy.type, at: copy.at, recipientCount: 2)]))
        await fake.holdAnswers(false)
        let result = await dropping.value
        #expect(result.outcome == .sent(recipients: 2))
        #expect(result.dropID == "d-ios")
        #expect(model.log.entries.last?.dropID == "d-ios")
        #expect(copies.isEmpty)
    }

    /// The loo you're still in says so once yours isn't waiting any more, however that came about.
    @Test(arguments: ["iOS sent it", "the app sent it", "refused", "too old"]) func theLooStopsSayingItsWaiting(_ how: String) async throws {
        let fake = FakePoopalzService(seed: .crowd())
        var clock = Date()
        let model = AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, now: { clock })
        await join(model)
        await fake.setOffline(true)
        let pal = try #require(model.pals.first)
        let audience = Audience.pals([pal.id])
        let result = await model.drop(.goodOl, to: audience)
        let loo = model.celebration(of: .goodOl, result, to: audience, dropID: nil)
        #expect(loo.message == AppModel.queuedWords && loo.room.landed == nil)
        let waiting = try #require(model.outbox.items.first)
        switch how {
        case "iOS sent it":
            await model.iPhoneSent(IPhoneSends.label(waiting), answer: try JSONEncoder.poopalz.encode(["drop": Drop(id: "d-ios", type: waiting.type, at: waiting.at, recipientCount: 1)]))
            await until { loo.room.landed != nil }
            #expect(loo.room.landed == "Sent to 1 pal.")
        case "the app sent it":
            await fake.setOffline(false)
            await model.flushOutbox(force: true)
            await until { loo.room.landed != nil }
            #expect(loo.room.landed == "Sent to 1 pal.")
        case "refused":
            await fake.setOffline(false)
            await fake.setFailNextDrops(1, with: .api(status: 400, code: "not_a_pal", message: "You can only drop on your pals."))
            await model.flushOutbox(force: true)
            await until { loo.room.landed != nil }
            #expect(try #require(loo.room.landed).hasPrefix("Logged privately."))
        default:
            clock += 25 * 3600
            await model.flushOutbox(force: true)
            await until { loo.room.landed != nil }
            #expect(loo.room.landed == AppModel.tooOldWords)
        }
        #expect(model.outbox.isEmpty)
    }

    /// Its loo is still up when Siri logs how the 🚨 ended, and that's what sends it.
    @Test func theLooStopsSayingItsWaitingWhenSiriLandsIt() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults)
        await join(model)
        await fake.setOffline(true)
        let warned = await model.drop(.warning, to: .all)
        let loo = model.celebration(of: .warning, warned, to: .all, dropID: nil)
        #expect(loo.message == AppModel.queuedWords)
        await fake.setOffline(false)
        let landed = await model.drop(.goodOl, to: .all)
        #expect(landed.entry == warned.entry && model.outbox.isEmpty)
        await until { loo.room.landed != nil }
        #expect(try #require(loo.room.landed).hasPrefix("Sent to "))
    }

    /// The 🚨 is too old to become this, or a shortcut has said already what it was. Only the 🚨 goes to your pals, so its loo,
    /// which now says how this ended, mustn't say this was sent.
    @Test(arguments: [false, true]) func aLooNeverSaysALandingWasSentWhenOnlyTheAlertWas(landedElsewhere: Bool) async throws {
        let fake = FakePoopalzService(seed: .crowd())
        var clock = Date()
        let model = AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, now: { clock })
        await join(model)
        await fake.setOffline(true)
        let warned = await model.drop(.warning, to: .all)
        let loo = model.celebration(of: .warning, warned, to: .all, dropID: nil)
        #expect(loo.message == AppModel.queuedWords)
        if landedElsewhere { _ = await model.drop(.spicy, to: .all) } else { clock += 61 * 60 }
        await model.land(.goodOl, in: loo.room)
        let said = try #require(loo.room.landed)
        await fake.setOffline(false)
        await model.flushOutbox(force: true)
        await model.logSaved()
        // The words come in a task of their own.
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.outbox.isEmpty)
        #expect(loo.room.landed == said)
        #expect(!said.contains("Sent to"))
    }

    @Test(arguments: [false, true]) func aLooSaysAWaitingPooWasDeleted(deletedFirst: Bool) async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        await fake.setOffline(true)
        let result = await model.drop(.goodOl, to: .all)
        #expect(result.outcome == .queued)
        if deletedFirst {
            model.deletePoo(result.entry)
            #expect(model.celebration(of: .goodOl, result, to: .all, dropID: nil).message == AppModel.deletedWords)
            return
        }
        let loo = model.celebration(of: .goodOl, result, to: .all, dropID: nil)
        #expect(loo.message == AppModel.queuedWords)
        model.deletePoo(result.entry)
        await until { loo.room.landed != nil }
        #expect(loo.room.landed == AppModel.deletedWords)
        #expect(model.outbox.isEmpty)
        await fake.setOffline(false)
        await model.flushOutbox(force: true)
        #expect(await fake.dropsMade == 0)
    }

    /// The server has it, but its answer hasn't come yet. So the loo can't say it won't be sent.
    @Test func aLooSaysOnlyThatAPooWasDeletedWhileItWasBeingSent() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        await fake.setOffline(true)
        let result = await model.drop(.goodOl, to: .all)
        let loo = model.celebration(of: .goodOl, result, to: .all, dropID: nil)
        await fake.setOffline(false)
        await fake.holdAnswers(true)
        let sending = Task { await model.flushOutbox(force: true) }
        for _ in 0..<500 where await fake.heldCount == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await fake.dropsMade == 1)
        model.deletePoo(result.entry)
        await until { loo.room.landed != nil }
        #expect(loo.room.landed == "You deleted this one.")
        await fake.holdAnswers(false)
        _ = await sending.value
        #expect(loo.room.landed == "You deleted this one.")
        #expect(model.outbox.isEmpty)
        for _ in 0..<500 where try await fake.feed(before: nil, limit: 50).items.contains(where: \.mine) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(try await !fake.feed(before: nil, limit: 50).items.contains(where: \.mine))
    }

    @Test func onePooDeletedWhileItsFirstTryFailsIsNotLeftWaiting() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        await fake.setFailNextDrops(100)
        await fake.holdAnswers(true)
        let dropping = Task { await model.drop(.goodOl, to: .all) }
        for _ in 0..<500 where await fake.heldCount == 0 { try await Task.sleep(for: .milliseconds(10)) }
        model.deletePoo(try #require(model.log.entries.first).id)
        await fake.holdAnswers(false)
        let result = await dropping.value
        #expect(result.outcome == .loggedOnly(AppModel.deletedWords))
        #expect(model.outbox.isEmpty)
    }

    /// iOS got it there, and the app never heard. A day later it still isn't one that never went.
    @Test func oneIOSGotThereIsNeverTooOld() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        var clock = Date()
        let model = AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, now: { clock })
        await join(model)
        await fake.setOffline(true)
        _ = await model.drop(.goodOl, to: .all)
        let waiting = try #require(model.outbox.items.first)
        await fake.setOffline(false)
        _ = try await fake.sendDrop(type: waiting.type, to: waiting.audience, clientID: waiting.id, at: waiting.at, live: nil, too: nil, loo: nil, says: Says(), brewed: nil)
        clock += 25 * 3600
        await model.flushOutbox(force: true)
        #expect(model.outbox.isEmpty)
        #expect(model.tooOld == 0)
        #expect(model.log.entries[0].dropID != nil)
        #expect(await fake.dropsMade == 1)
    }

    @Test func oneTooOldToSendSaysSoOnceToItsOwner() async {
        let fake = FakePoopalzService(seed: .crowd())
        var clock = Date()
        let model = AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, now: { clock })
        await join(model)
        await fake.setOffline(true)
        let words = model.words(for: await model.drop(.goodOl, to: .all).outcome, to: .all)
        #expect(words == AppModel.queuedWords)
        #expect(model.sayTooOld() == nil)
        clock += 25 * 3600
        await model.flushOutbox(force: true)
        #expect(model.outbox.isEmpty)
        #expect(self.model(fake).tooOld == 1)
        #expect(model.sayTooOld()?.contains("still in your log") == true)
        #expect(model.sayTooOld() == nil)
        #expect(self.model(fake).tooOld == 0)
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

    /// Someone with one poo waiting for signal, which says "first". The signal is back, and the app hasn't noticed.
    private func oneWaiting(tries: Int = 1, now: @escaping () -> Date = Date.init) async -> (AppModel, FakePoopalzService) {
        let fake = FakePoopalzService(seed: .crowd())
        let model = AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, now: now)
        await join(model)
        await fake.setOffline(true)
        _ = await model.drop(.goodOl, to: .all, says: Says(words: "first"))
        for _ in 1..<tries { await model.flushOutbox(force: true) }
        await fake.setOffline(false)
        return (model, fake)
    }

    /// The first has the longer wait before it's tried again.
    @Test func whenALaterPooIsDueTheOneBeforeItGoesFirst() async {
        var clock = Date.now
        let (model, fake) = await oneWaiting(tries: 6) { clock }
        await fake.setOffline(true)
        _ = await model.drop(.coffee, to: .all, says: Says(words: "second"))
        await fake.setOffline(false)
        clock += 6
        await model.flushOutbox()
        #expect(await fake.said.map(\.words) == ["first", "second"])
        #expect(model.outbox.isEmpty)
    }

    @Test func aNewPooGoesAfterTheOneThatsWaiting() async {
        let (model, fake) = await oneWaiting()
        #expect(await model.drop(.coffee, to: .all, says: Says(words: "second")).outcome == .sent(recipients: 3))
        #expect(await fake.said.map(\.words) == ["first", "second"])
        #expect(model.outbox.isEmpty)
    }

    @Test func aNewPooWaitsWhenTheOneBeforeItCantGetThrough() async {
        let (model, fake) = await oneWaiting()
        await fake.setFailNextDrops(1)
        #expect(await model.drop(.coffee, to: .all, says: Says(words: "second")).outcome == .queued)
        #expect(await fake.said.isEmpty)
        #expect(model.outbox.items.map { $0.says?.words } == ["first", "second"])
        #expect(model.outbox.items.map(\.attempts) == [2, 1], "The first was tried, and the second waited")
    }

    @Test func twoNewPoosKeepTheirOrder() async throws {
        let (model, fake) = await oneWaiting()
        await fake.holdAnswers(true)
        let second = Task { await model.drop(.coffee, to: .all, says: Says(words: "second")).outcome }
        try await wait { await fake.heldCount == 1 }
        let third = Task { await model.drop(.giant, to: .all, says: Says(words: "third")).outcome }
        try await wait { model.log.count == 3 }
        await fake.answerOne()
        try await wait { await fake.said.count == 2 }
        try await Task.sleep(for: .milliseconds(200))
        #expect(await fake.said.map(\.words) == ["first", "second"], "The third went before the second was answered")
        await fake.holdAnswers(false)
        #expect(await second.value == .sent(recipients: 3))
        #expect(await third.value == .sent(recipients: 3))
        #expect(await fake.said.map(\.words) == ["first", "second", "third"])
    }

    /// The phone's clock is ten minutes slow here, so which clock a poo's time came from shows.
    @Test func aPooThatWaitedItsTurnKeepsTheTimeItHappened() async throws {
        var clock = Date.now.addingTimeInterval(-600)
        let (model, fake) = await oneWaiting { clock }
        await fake.holdAnswers(true)
        let second = Task { await model.drop(.coffee, to: .all).outcome }
        try await wait { await fake.heldCount == 1 && model.log.count == 2 }
        let happened = try #require(model.log.entries.last?.at)
        clock += 180
        await fake.holdAnswers(false)
        #expect(await second.value == .sent(recipients: 3))
        #expect(model.feed.first { $0.mine && $0.type == .coffee }?.at == happened)
        #expect(await model.drop(.pizza, to: .all).outcome == .sent(recipients: 3))
        let prompt = try #require(model.feed.first { $0.mine && $0.type == .pizza }?.at)
        #expect(prompt > clock.addingTimeInterval(300), "A prompt one took the phone's time over the server's")
    }

    @Test func aWarningNobodyHeardLandsAtTheTimeInYourLog() async throws {
        var clock = Date.now.addingTimeInterval(-3000)
        let fake = FakePoopalzService(seed: .crowd())
        let model = AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, now: { clock })
        await join(model)
        await fake.setOffline(true)
        #expect(await model.drop(.warning, to: .all).outcome == .queued)
        await fake.setOffline(false)
        clock += 1200
        #expect(await model.drop(.pizza, to: .all).outcome == .sent(recipients: 3))
        let logged = try #require(model.log.entries.last)
        #expect(logged.type == .pizza)
        #expect(model.feed.first { $0.mine && $0.type == .pizza }?.at == logged.at)
    }

    @Test func aWarningWaitingItsTurnStillBecomesWhatItTurnedOutToBe() async throws {
        let (model, fake) = await oneWaiting()
        await fake.holdAnswers(true)
        let warning = Task { await model.drop(.warning, to: .all).dropID }
        try await wait { await fake.heldCount == 1 && model.log.count == 2 }
        let landing = Task { await model.drop(.pizza, to: .all).dropID }
        try await wait { model.log.entries.contains { $0.type == .pizza } }
        await fake.holdAnswers(false)
        let warned = await warning.value
        #expect(warned != nil)
        #expect(await landing.value == warned)
        #expect(model.feed.filter(\.mine).map(\.type) == [.pizza, .goodOl])
        #expect(model.outbox.isEmpty)
    }

    @Test func aWarningThatFailsBeforeItsTurnGoesOnceAsWhatItTurnedOutToBe() async throws {
        let (model, fake) = await oneWaiting()
        await fake.holdAnswers(true)
        await fake.setFailNextDrops(1)
        let warning = Task { await model.drop(.warning, to: .all).outcome }
        try await wait { await fake.heldCount == 1 && model.log.count == 2 }
        let landing = Task { await model.drop(.pizza, to: .all).outcome }
        try await wait { model.log.entries.contains { $0.type == .pizza } }
        await fake.holdAnswers(false)
        // It hears once the log is saved. What it became may have gone by then.
        let warned = await warning.value
        #expect(warned == .queued || warned == .sent(recipients: 3))
        #expect(await landing.value == .sent(recipients: 3))
        #expect(await fake.dropsMade == 2)
        #expect(model.outbox.isEmpty)
    }

    @Test func aPooDeletedWhileItWaitsItsTurnIsNotSent() async throws {
        let (model, fake) = await oneWaiting()
        await fake.holdAnswers(true)
        let second = Task { await model.drop(.coffee, to: .all, says: Says(words: "second")).outcome }
        try await wait { await fake.heldCount == 1 }
        model.deletePoo(try #require(model.log.entries.last?.id))
        await fake.holdAnswers(false)
        _ = await second.value
        #expect(await fake.said.map(\.words) == ["first"])
        #expect(model.outbox.isEmpty)
    }

    @Test func aNewPooGoesAfterOneThatsOnItsWay() async throws {
        let (model, fake) = await oneWaiting()
        await fake.holdAnswers(true)
        let resending = Task { await model.flushOutbox(force: true) }
        try await wait { await fake.heldCount == 1 }
        let second = Task { await model.drop(.coffee, to: .all, says: Says(words: "second")).outcome }
        try await wait { model.log.count == 2 }
        try await Task.sleep(for: .milliseconds(200))
        #expect(await fake.heldCount == 1, "The second went before the first was answered")
        await fake.holdAnswers(false)
        await resending.value
        #expect(await second.value == .sent(recipients: 3))
        #expect(await fake.said.map(\.words) == ["first", "second"])
    }

    /// Otherwise one the server keeps failing on would hold up the rest for a day.
    @Test func aPooTheServerFailsOnDoesntHoldUpTheNext() async {
        let (model, fake) = await oneWaiting()
        await fake.setFailNextDrops(1, with: .api(status: 500, code: "internal", message: ""))
        #expect(await model.drop(.coffee, to: .all, says: Says(words: "second")).outcome == .sent(recipients: 3))
        #expect(await fake.said.map(\.words) == ["second"])
        #expect(model.outbox.items.map { $0.says?.words } == ["first"])
    }

    /// What you wrote waits with the poo, and the pal it answers does too.
    @Test func yourWordsAndWhoYouAnsweredWaitWithIt() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        await fake.setOffline(true)
        _ = await model.drop(.goodOl, to: .all, too: "drop-theirs", says: Says(line: 3, words: "Avada cadabra"))
        #expect(model.outbox.items.first?.too == "drop-theirs")
        await fake.setOffline(false)
        await model.flushOutbox(force: true)
        #expect(await fake.said == [Says(line: 3, words: "Avada cadabra")])
        #expect(model.feed.first?.words == "Avada cadabra")
    }

    @Test func whatWasBrewingBecomesWhatItTurnedOutToBe() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        let warned = await model.drop(.warning, to: .all)
        let room = model.celebration(of: .warning, warned, to: .all, dropID: warned.dropID).room
        #expect(room.isBrewing)
        room.appeared(on: UUID())
        await until { !room.people.isEmpty }
        await model.land(.pizza, in: room)
        #expect(!room.isBrewing && room.kind == .pizza && room.landed == "Your pals can see how it ended.")
        // Your face too: this stand-in never says it back.
        #expect(room.people.map(\.kind) == [.pizza])
        #expect(model.log.entries.map(\.type) == [.pizza])
        #expect(model.log.entries.map(\.dropID) == [warned.dropID])
        #expect(model.feed.filter(\.mine).map(\.type) == [.pizza])
        #expect(model.unasked?.id == warned.entry)
        // The next one is another.
        let next = await model.drop(.spicy, to: .all)
        #expect(next.entry != warned.entry && next.dropID != warned.dropID)
        // From the wheel, after leaving.
        let again = await model.drop(.warning, to: .all)
        #expect(await model.drop(.baby, to: .all).dropID == again.dropID)
        #expect(model.log.entries.map(\.type) == [.pizza, .spicy, .baby])
        // Two feelings are two.
        _ = await model.drop(.warning, to: .all)
        _ = await model.drop(.warning, to: .all)
        #expect(model.log.count == 5)
    }

    @Test func oneThatNeverWentGoesAsWhatItTurnedOutToBe() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        await fake.setFailNextDrops(1)
        let sam = Audience.pals(["pal-maya"])
        let warned = await model.drop(.warning, to: sam, says: Says(line: 2, words: "Pray for me"))
        #expect(warned.outcome == .queued)
        let room = model.celebration(of: .warning, warned, to: .all, dropID: warned.dropID).room
        await model.land(.pizza, in: room)
        #expect(model.outbox.isEmpty)
        #expect(model.log.entries.map(\.type) == [.pizza])
        #expect(room.dropID == model.log.entries[0].dropID && room.dropID != nil)
        #expect(await fake.dropsMade == 1)
        // To whoever the 🚨 was for, in the words it had.
        #expect(await fake.sentTo == [sam])
        #expect(await fake.said == [Says(line: 2, words: "Pray for me")])
    }

    /// A line about a 🚨 is no good for the 🍕 it became.
    @Test func ourLineIsAboutWhatItTurnedOutToBe() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        // One after another, so it's never the last 🍕 line again.
        for last in 0..<Says.count(for: .pizza) {
            _ = await model.drop(.pizza, to: .all, says: Says(line: last))
            await fake.setFailNextDrops(1)
            let warned = await model.drop(.warning, to: .all, says: Says(line: last))
            await model.land(.pizza, in: model.celebration(of: .warning, warned, to: .all, dropID: warned.dropID).room)
            let sent = try #require(await fake.said.last?.line)
            #expect(sent != last)
            #expect(model.feed.first?.ourLine == Says.line(sent, for: .pizza, name: "Ari"))
        }
    }

    /// Sent with no signal, it's still the line you saw. The next one starts at another, and 🎲 gets back to it.
    @Test func theLineYouPickedWaitsWithItAndIsntOfferedNext() async {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake), pick = WheelPick()
        await join(model)
        await fake.setOffline(true)
        for _ in 0..<20 {
            let says = pick.says(for: .goodOl)
            _ = await model.drop(.goodOl, to: .all, says: says)
            #expect(model.outbox.items.last?.says == says)
            pick.isSending = true
            pick.sent(model.lastLines)
            #expect(pick.says(for: .goodOl) == says)
            pick.startAgain(after: model.lastLines)
            #expect(pick.number(for: .goodOl) != says.line)
            var offered: Set<Int> = []
            for _ in 0..<Says.count(for: .goodOl) { offered.insert(pick.number(for: .goodOl)); pick.rolls += 1 }
            #expect(offered.count == Says.count(for: .goodOl))
        }
        // Siri picks one itself, and the card steers round that too.
        for _ in 0..<20 {
            pick.startAgain(after: model.lastLines)
            _ = await model.drop(.pizza, to: .all)
            pick.sent(model.lastLines)
            #expect(pick.number(for: .pizza) != model.lastLines["pizza"])
        }
    }

    /// Off the screen it brewed on, it's one from the last hour or it's another.
    @Test func whatBrewedLongAgoIsAnother() async {
        var now = Date.now
        let model = AppModel(api: FakePoopalzService(seed: .crowd()), tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, now: { now })
        await join(model)
        _ = await model.drop(.warning, to: .all)
        now += 3700
        _ = await model.drop(.baby, to: .all)
        #expect(model.log.entries.map(\.type) == [.warning, .baby])
    }

    /// A shortcut can say what it was while its screen is still up.
    @Test func oneThatLandedElsewhereIsStillOnePoo() async {
        let model = model(FakePoopalzService(seed: .crowd()))
        await join(model)
        let warned = await model.drop(.warning, to: .all)
        let room = model.celebration(of: .warning, warned, to: .all, dropID: warned.dropID).room
        model.logPrivately(.spicy)
        await model.land(.pizza, in: room)
        #expect(model.log.entries.map(\.type) == [.pizza])
        #expect(model.feed.filter(\.mine).map(\.type) == [.pizza])
    }

    @Test func aGoodbyeDoesntFlushWhatLandsAfterIt() async {
        let model = model(FakePoopalzService(seed: .crowd()))
        await join(model)
        let warned = await model.drop(.warning, to: .all)
        let trying = Task<Void, Never> { try? await Task.sleep(for: .seconds(60)) }
        PlayRoom.goodbyes[warned.dropID!] = trying
        _ = await model.drop(.pizza, to: .all)
        #expect(trying.isCancelled)
    }

    @Test func saysWhenYourWordsDidntGoAndDoesntOfferThemAgain() async {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        await fake.setRefusesWords(true)
        let result = await model.drop(.goodOl, to: .all, says: Says(line: 1, words: "Something awful"))
        #expect(model.celebration(of: .goodOl, result, to: .all, dropID: result.dropID).message.contains("Your words didn't fit"))
        #expect(model.ownWords.isEmpty)
    }

    @Test func keepsTheLastThreeYouWroteAndForgetsThemWithTheAccount() async {
        let model = model(FakePoopalzService(seed: .crowd()))
        await join(model)
        for words in ["One", "Two", "Three", "Two", "Four"] { model.remember(words) }
        #expect(model.ownWords == ["Four", "Two", "Three"])
        await model.signOut()
        #expect(model.ownWords.isEmpty)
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
        _ = await model.drop(.coffee, to: .pals(["pal-felix"]))
        let relaunched = self.model(fake)
        #expect(relaunched.outbox.items.map(\.audience) == [.pals(["pal-felix"])])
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
        defaults.set(try JSONEncoder.poopalz.encode([Pal(id: "pal-felix", name: "Felix")]), forKey: "poopalz.pals")
        let model = model(FakePoopalzService())
        #expect(model.pals.count == 1)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        #expect(model.step == .profile)
        #expect(model.account == nil)
        #expect(model.pals.isEmpty)
        try await model.createAccount(name: "Ari", handle: "poopalz_ari")
        #expect(model.step == .duo)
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
        await model.logSaved()
        // A fresh model reads the same log back from disk.
        let again = self.model()
        #expect(again.log.entries[0].notices == [.blood])
    }

    @Test func onlyWhoYouPickSeesHowItWentUntilYouTakeItBack() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        await fake.setBowl(["pal-felix", "pal-maya"])
        let model = model(fake)
        await join(model)
        await model.refreshPals()
        let id = await model.drop(.spicy, to: .all).entry
        let drop = try #require(model.log.entries[0].dropID)
        model.addDetails(to: id, bristol: .six, notices: [])
        await model.syncBowl()
        #expect(await fake.shown.isEmpty)
        /// Waits for what the last change sent.
        func seen() async -> [String: String]? {
            for _ in 0..<50 where defaults.stringArray(forKey: "poopalz.toShow.\(model.account!.id)")?.isEmpty == false { try? await Task.sleep(for: .milliseconds(100)) }
            return await fake.shown[drop]?.mapValues(\.words)
        }
        model.show(id, to: ["pal-felix"])
        #expect(await seen() == ["pal-felix": "Type 6: mushy, fluffy pieces"])
        #expect(model.innerBowl.map(\.id) == ["pal-felix"])
        model.changeDetails(of: id) { ($0.ate, $0.ateNote) = (["spicy"], "Vindaloo") }
        #expect(await seen() == ["pal-felix": "Type 6: mushy, fluffy pieces · 🌶️"])
        // Offline it waits, and goes next time.
        await fake.setOffline(true)
        model.show(id, to: ["pal-maya"])
        try await Task.sleep(for: .seconds(1.5))
        await fake.setOffline(false)
        await model.syncBowl()
        #expect(await seen()?.keys.sorted() == ["pal-maya"])
        // As does filling it in again after it's been taken back.
        model.show(id, to: [])
        #expect(await seen() == [:])
        model.show(id, to: ["pal-maya"])
        #expect(await seen()?.keys.sorted() == ["pal-maya"])
        // Emptying your log takes it back too.
        model.deleteLog()
        #expect(await seen() == [:])
    }

    @Test func aPrivatePictureIsShrunkAndGoesWithTheLog() async throws {
        let model = model()
        await join(model)
        let first = await model.drop(.baby, to: .all).entry
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let big = UIGraphicsImageRenderer(size: CGSize(width: 3200, height: 800), format: format).image { UIColor.brown.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 3200, height: 800)) }
        try await model.keepPicture(big, for: first)
        // Still there after a relaunch.
        #expect(self.model().privatePictures.picture(of: first)?.size == CGSize(width: 1600, height: 400))
        // It counts as an answer to "How'd it go?".
        #expect(model.unasked == nil)
        model.deleteLog()
        #expect(!model.privatePictures.has(first))
        // One that was still loading when the log went.
        try await model.keepPicture(big, for: first)
        #expect(!model.privatePictures.has(first))
        let second = await model.drop(.baby, to: .all).entry
        try await model.keepPicture(big, for: second)
        // Signing out leaves the log here, and the picture with it. Deleting the account doesn't.
        await model.signOut()
        #expect(model.privatePictures.has(second))
        await join(model)
        try await model.deleteAccount()
        #expect(!model.privatePictures.has(second))
    }

    @Test func whereIsKeptOnlyOnceYouTurnItOnAndForgottenWhenYouTurnItOff() async throws {
        var answer = Whereabouts.notAllowed
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(api: FakePoopalzService(seed: .crowd()), tokens: MemoryTokenStore(), logFile: GutLogFile(url: folder.appendingPathComponent("log.json")), defaults: defaults,
                             whereabouts: { _ in answer })
        await join(model)
        #expect(await !model.rememberWhere())
        #expect(!model.remembersWhere)
        answer = .here([51.51, -0.13])
        model.logPrivately(.baby)
        #expect(await model.rememberWhere())
        model.logPrivately(.pizza)
        await until { model.log.entries.last?.spot != nil }
        #expect(model.log.entries.map(\.spot) == [nil, [51.51, -0.13]])
        await model.logSaved()
        let saved = GutLogFile(url: folder.appendingPathComponent("log.json"))
        #expect(try saved.load().entries.map(\.spot) == [nil, [51.51, -0.13]])
        model.forgetWhere()
        #expect(model.log.entries.allSatisfy { $0.spot == nil })
        await model.logSaved()
        #expect(try !saved.load().hasSpots)
        #expect(!model.remembersWhere)
        // On again, until it's turned off in Settings.
        #expect(await model.rememberWhere())
        #expect(model.remembersWhere)
        model.logPrivately(.pizza)
        await until { model.log.hasSpots }
        #expect(model.log.hasSpots)
        answer = .notAllowed
        model.logPrivately(.pizza)
        #expect(!model.stoppedRememberingWhere)
        await until { !model.remembersWhere }
        #expect(!model.remembersWhere)
        // iOS turned it off, so Me says so until you've seen why in Settings, and Settings until it's on again.
        #expect(model.saysWhereStopped)
        model.sawWhereStopped()
        #expect(!model.saysWhereStopped)
        #expect(model.stoppedRememberingWhere)
        // iOS says no again: still off, still for the same reason.
        #expect(await !model.rememberWhere())
        #expect(model.stoppedRememberingWhere)
        answer = .here([51.51, -0.13])
        #expect(await model.rememberWhere())
        #expect(!model.stoppedRememberingWhere)
        // A second time is news again.
        answer = .notAllowed
        model.logPrivately(.pizza)
        await until { model.saysWhereStopped }
        #expect(model.saysWhereStopped)
        // The places are still there to forget, and forgetting them is your own no.
        #expect(model.log.hasSpots)
        model.forgetWhere()
        #expect(!model.log.hasSpots)
        #expect(!model.stoppedRememberingWhere)
    }

    @Test func aPalWhoNeverGotThePooIsNotSaidToSeeIt() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        await fake.setBowl(["pal-felix", "pal-maya"])
        let model = model(fake)
        await join(model)
        await model.refreshPals()
        let id = await model.drop(.spicy, to: .pals(["pal-maya"])).entry
        let drop = try #require(model.log.entries[0].dropID)
        model.addDetails(to: id, bristol: .six, notices: [])
        await model.syncBowl()
        model.show(id, to: ["pal-felix", "pal-maya"])
        for _ in 0..<50 where model.neverGot[id] == nil { try? await Task.sleep(for: .milliseconds(100)) }
        #expect(model.neverGot[id] == ["pal-felix"])
        #expect(model.log.entries[0].shown == ["pal-maya"])
        #expect(await fake.shown[drop]?.keys.sorted() == ["pal-maya"])
        // Trying somebody else is a fresh start.
        model.show(id, to: ["pal-maya"])
        #expect(model.neverGot[id] == nil)
    }

    /// Your other phone empties the log, or changes a poo, before it hears that a pal can see one.
    @Test func whatYourOtherPhoneChangesReachesPalsToo() async throws {
        let (fake, keys) = (service(for: "ari"), MemoryLogKeyStore())
        await fake.setBowl(["pal-felix"])
        func phone(_ name: String) async throws -> AppModel {
            let defaults = UserDefaults(suiteName: "poopalz.tests.\(UUID().uuidString)")!
            let model = AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("\(name)/log.json")), defaults: defaults, logKeys: keys)
            try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
            await model.syncLog()
            return model
        }
        let one = try await phone("one")
        let id = await one.drop(.spicy, to: .all).entry
        one.addDetails(to: id, bristol: .six, notices: [.blood])
        await one.syncLog()
        let two = try await phone("two")
        // A change may not be there the first time, so each wait asks again.
        func wait(until ready: @MainActor () async -> Bool) async {
            for _ in 0..<50 where !(await ready()) {
                try? await Task.sleep(for: .milliseconds(100))
                await one.syncLog()
                await two.syncLog()
            }
        }
        await wait { two.log.entries.first?.bristol == .six }
        let drop = try #require(two.log.entries.first?.dropID)
        func sees(_ ready: ([String: ShownDetails]?) -> Bool) async -> Bool {
            await wait { ready(await fake.shown[drop]) }
            return ready(await fake.shown[drop])
        }
        one.show(id, to: ["pal-felix"])
        #expect(await sees { $0?["pal-felix"]?.notices == ["blood"] })
        two.addDetails(to: id, bristol: .six, notices: [])
        await one.syncLog()
        await two.syncLog()
        #expect(await sees { $0?["pal-felix"].map { $0.notices == nil } == true })
        two.deleteLog()
        await two.syncLog()
        await one.syncLog()
        #expect(await sees { $0 == [:] })

        // One deleted there before this phone could send it doesn't go.
        await fake.setFailNextDrops(100)
        let waiting = await one.drop(.goodOl, to: .all)
        let (late, loo) = (waiting.entry, one.celebration(of: .goodOl, waiting, to: .all, dropID: nil))
        #expect(one.outbox.count == 1)
        await wait { two.log.entries.contains { $0.id == late } }
        two.deletePoo(late)
        await wait { one.log.count == 0 }
        #expect(one.log.count == 0)
        #expect(one.outbox.isEmpty)
        await until { loo.room.landed != nil }
        #expect(loo.room.landed == AppModel.deletedWords)

        // One deleted there while this phone was sending it is taken back, though the other never knew it was sent.
        await fake.setFailNextDrops(0)
        await fake.holdAnswers(true)
        let sending = Task { await one.drop(.goodOl, to: .all) }
        await wait { two.log.count == 1 }
        #expect(two.log.entries.first?.dropID == nil)
        await fake.holdAnswers(false)
        let sent = try #require(await sending.value.dropID)
        two.deletePoo(try #require(two.log.entries.first?.id))
        await wait { (try? await fake.feed(before: nil, limit: 50).items.contains { $0.id == sent }) == false }
        #expect(try await !fake.feed(before: nil, limit: 50).items.contains { $0.id == sent })
        #expect(one.log.count == 0)
    }

    @Test func aBadgeIsEarnedOnce() async {
        let model = model()
        await join(model)
        let first = await model.drop(.pizza, to: .all, says: Says(words: "went for it")).entry
        #expect(model.log.badges == [.poet])
        let second = await model.drop(.pizza, to: .all, says: Says(words: "went again")).entry
        #expect(model.log.entries.filter { !$0.earned.isEmpty }.map(\.id) == [first] && first != second)
        // One nobody was sent has no words to read.
        for type in PooType.allCases { _ = await model.drop(type, to: .pals([])) }
        #expect(model.log.badges.contains(.fullMenu))
    }

    @Test func theLineUnderTheWheelAsksAboutTheLastOneUntilAnswered() async {
        let model = model()
        await join(model)
        let first = model.logPrivately(.baby).id
        #expect(model.unasked?.id == first)
        // Closed empty, so it isn't offered again, and the line goes there and then. The next one is.
        await confirmation { redrawn in
            withObservationTracking { _ = model.unasked } onChange: { redrawn() }
            model.asked(first)
        }
        #expect(model.unasked == nil)
        let second = model.logPrivately(.baby).id
        #expect(model.unasked?.id == second)
        model.addDetails(to: second, bristol: .four, notices: [])
        #expect(model.unasked == nil)
        // 🚨 hasn't gone anywhere yet.
        _ = model.logPrivately(.warning)
        #expect(model.unasked == nil)
    }

    @Test func onePastMidnightIsStillAskedAbout() async {
        var now = Calendar.current.startOfDay(for: .now).addingTimeInterval(-120)
        let model = AppModel(api: FakePoopalzService(seed: .crowd()), tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, now: { now })
        await join(model)
        let late = model.logPrivately(.baby).id
        now += 300
        #expect(model.unasked?.id == late)
        now += 12 * 3600
        #expect(model.unasked == nil)
    }

    /// Siri and Shortcuts offer every kind on the wheel, by its own name.
    @Test func siriKnowsEveryKind() {
        #expect(PooKind.allCases.map(\.rawValue) == ([.warning] + PooType.onTheWheel).map(\.rawValue))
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
        let nina = try await model.addPal(code: "https://poopalz.com/p/NINA4242")
        #expect(nina.name == "Nina")
        #expect(model.pals.count == 4)
        try await model.mute(nina, true)
        await model.refreshPals()
        #expect(model.pals.filter { $0.muted == true }.map(\.name) == ["Nina"])
        try await model.removePal(nina)
        #expect(model.pals.count == 3)
        await #expect(throws: PoopalzServiceError.self) { _ = try await model.addPal(code: "nope nope") }
    }

    /// What's under the wheel is what goes.
    @Test func theWheelSaysWhoGetsIt() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake), pick = WheelPick()
        #expect(pick.who(model) == "To all your pals", "nobody has loaded yet, so there may be somebody")
        #expect(pick.brewing(model) == "Sends all your pals a poo warning instead, right away")
        await join(model)
        await model.refreshPals()
        let pals = model.pals
        #expect(pick.who(model) == "To all 3 pals")
        #expect(pick.brewing(model) == "Sends all 3 pals a poo warning instead, right away")
        #expect(pick.audience(of: pals) == .all)
        await fake.setOffline(true)
        await model.refreshPals()
        #expect(pick.brewing(model) == "Sends all 3 pals a poo warning instead, once you're back online")
        await fake.setOffline(false)
        await model.refreshPals()
        pick.chosen = [pals[1].id]
        #expect(pick.who(model) == "To \(pals[1].name)")
        #expect(pick.brewing(model) == "Sends \(pals[1].name) a poo warning instead, right away")
        #expect(pick.audience(of: pals) == .pals([pals[1].id]))
        pick.words = "  Avada cadabra "
        #expect(pick.says(for: .goodOl).words == "Avada cadabra")
        #expect(pick.says(for: .warning).words == "Avada cadabra")
        #expect(pick.brewing(model) == "Sends \(pals[1].name) a poo warning with your words, right away")
        pick.startAgain()
        #expect(pick.who(model) == "To all 3 pals")
        #expect(pick.says(for: .goodOl).words == nil)
        for pal in pals.dropFirst() { try await model.removePal(pal) }
        #expect(pick.who(model) == "To \(pals[0].name)")
        try await model.removePal(pals[0])
        #expect(pick.who(model) == "No pals yet. It still goes in your log.")
        #expect(pick.brewing(model) == "Goes in your log right away. Nobody is told.")
    }

    /// Picking Felix never turns into telling everybody because Felix has gone.
    @Test func aPickedPalWhoLeavesIsNobodyNotEverybody() async throws {
        let model = model(), pick = WheelPick()
        await join(model)
        await model.refreshPals()
        let pals = model.pals
        pick.chosen = [pals[0].id]
        try await model.removePal(pals[0])
        #expect(pick.audience(of: model.pals) == .pals([]))
        #expect(pick.who(model) == "To nobody. It still goes in your log.")
        #expect(pick.brewing(model) == "Goes in your log right away. Nobody is told.")
        #expect(pick.isNobody(model))
        // Only you can make it everybody: "All pals", or unpicking the last one.
        pick.toggle(pals[1], of: model.pals)
        #expect(pick.audience(of: model.pals) == .pals([pals[1].id]))
        pick.toggle(pals[1], of: model.pals)
        #expect(pick.audience(of: model.pals) == .all)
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
        // Tapped on the wheel already, it still closes whatever sheet is up there.
        let visit = model.visit
        model.open(QuickDrop.url())
        #expect(model.quickPick == nil)
        #expect(model.clearsWheel)
        #expect(model.visit == visit + 1)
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
        model.open(URL(string: "https://poopalz.com/p/nina4242")!)
        #expect(model.pendingInvite == "nina4242")
        #expect(model.tab == .pals)
        model.pendingInvite = nil
        model.open(URL(string: "https://example.com/p/nina4242")!)
        #expect(model.pendingInvite == nil)
    }

    @Test func aDeadInviteLinkSaysSoWithoutOfferingAPal() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        // However slow the machine, only the answer can end the wait.
        model.answerPatience = .seconds(600)
        model.open(URL(string: "https://poopalz.com/p/goneaway")!)
        var offered = false
        try await wait { offered = offered || model.offersInvite; return model.inviteIsDead }
        #expect(!offered)
        #expect(!model.offersInvite)
        #expect(self.model(fake).pendingInvite == nil, "it isn't asked about again next time")
        // The next link starts over.
        model.open(URL(string: "https://poopalz.com/p/nina4242")!)
        #expect(!model.inviteIsDead)
        try await wait { model.offersInvite }
        #expect(model.inviter?.name == "Nina")
    }

    @Test func onAPoorConnectionTheOfferWaitsForTheAnswer() async throws {
        let links: [(String, String?)] = [("nina4242", "Nina"), ("goneaway", nil)]
        for (code, name) in links {
            let fake = FakePoopalzService(seed: .crowd())
            let model = model(fake)
            await join(model)
            await fake.setOffline(true)
            model.open(URL(string: "https://poopalz.com/p/\(code)")!)
            try await wait { model.offersInvite }
            #expect(model.inviter == nil)
            #expect(!model.inviteIsDead, "no answer isn't a no")
            await fake.setOffline(false)
            // It asks again within two seconds of the last try.
            for _ in 0..<400 where model.inviter == nil && !model.inviteIsDead { try await Task.sleep(for: .milliseconds(10)) }
            #expect(model.inviter?.name == name)
            #expect(model.inviteIsDead == (name == nil))
            #expect(model.offersInvite == (name != nil))
        }
    }

    @Test func aMangledInviteLinkIsDeadToo() async throws {
        let model = model()
        for joined in [false, true] {
            if joined { await join(model) }
            for link in ["https://poopalz.com/p/nina4242)", "https://poopalz.com/p/", "poopalz://p/n!"] {
                model.closeDeadInvite()
                model.pendingInvite = "nina4242"
                model.open(URL(string: link)!)
                #expect(model.inviteIsDead, "\(link)")
                #expect(model.pendingInvite == nil, "the older invite went with it")
            }
        }
        model.closeDeadInvite()
        for link in ["https://poopalz.com/p/\(model.account!.inviteCode)", "https://example.com/p/nina)", "poopalz://drop/coffee"] {
            model.open(URL(string: link)!)
            #expect(!model.inviteIsDead, "\(link)")
        }
    }

    @Test func tappingADeadLinkAgainNeverOffersIt() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        await fake.holdAnswers(true)
        let link = URL(string: "https://poopalz.com/p/goneaway")!
        model.answerPatience = .milliseconds(100)
        model.open(link)
        // The second tap's wait outlasts the test, however slow the machine.
        model.answerPatience = .seconds(600)
        model.open(link)
        try await Task.sleep(for: .milliseconds(500))
        #expect(!model.offersInvite, "the first tap's wait ended the second's")
        await fake.holdAnswers(false)
        try await wait { model.inviteIsDead }
        #expect(!model.offersInvite)
    }

    @Test func aPastedInviteReplacesALinkStillBeingAskedAbout() async throws {
        let fake = FakePoopalzService(seed: .init(invites: FakePoopalzService.Seed.crowd().invites))
        let model = model(fake)
        model.answerPatience = .seconds(600)
        await fake.holdAnswers(true)
        model.open(URL(string: "https://poopalz.com/p/goneaway")!)
        try await wait { await fake.heldCount == 1 }
        await fake.holdNoMoreAnswers()
        #expect(await model.claimInvite("nina4242"))
        #expect(model.offersInvite)
        // The link's answer comes too late to matter.
        await fake.holdAnswers(false)
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.offersInvite)
        #expect(model.inviter?.name == "Nina")
        #expect(!model.inviteIsDead)
    }

    @Test func aDeadInviteLinkSaysSoDuringFirstRun() async throws {
        let model = model(FakePoopalzService())
        model.open(URL(string: "https://poopalz.com/p/goneaway")!)
        try await wait { model.inviteIsDead }
        #expect(model.pendingInvite == nil)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        #expect(model.inviteIsDead, "signing in took it away")
        try await model.createAccount(name: "Ari", handle: "turd_ferguson")
        #expect(model.inviteIsDead, "signing up took it away")
        model.closeDeadInvite()
        model.open(URL(string: "https://poopalz.com/p/goneaway")!)
        try await wait { model.inviteIsDead }
        #expect(model.step == .duo)
        #expect(model.stepError == nil)
    }

    @Test(arguments: ["nina4242", "goneaway"], [false, true])
    func anInviteTappedOfflineInFirstRunIsAnsweredWhenTheNetworkIsBack(code: String, leaves: Bool) async throws {
        let name = code == "nina4242" ? "Nina" : nil
        let fake = FakePoopalzService(seed: .init(invites: FakePoopalzService.Seed.crowd().invites))
        let model = model(fake)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await model.createAccount(name: "Ari", handle: "poopalz_ari")
        #expect(model.pals.isEmpty)
        await fake.setOffline(true)
        model.answerPatience = .milliseconds(10)
        model.open(URL(string: "https://poopalz.com/p/\(code)")!)
        try await wait { model.stepError != nil && model.offersInvite }
        #expect(!model.inviteIsDead, "no answer isn't a no")
        #expect(model.pendingInvite == code)
        model.answerPatience = .seconds(600)
        await fake.setOffline(false)
        if leaves {
            model.finishOnboarding()
            #expect(!model.offersInvite, "it's asked about before it's offered")
        }
        // The next try can be a few seconds off.
        for _ in 0..<1000 where !model.inviteIsDead && model.inviter == nil && model.pals.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.inviteIsDead == (name == nil))
        #expect((model.inviter?.name ?? model.pals.first?.name) == name)
        if name == nil { #expect(!model.offersInvite) }
        if !leaves { #expect(model.stepError == nil) }
    }

    /// Turning the page or `visit` would close whatever you've opened since, and lose what you've typed there.
    @Test(arguments: [false, true]) func aLateAnswerInFirstRunLeavesWhatYouOpenedAlone(leaves: Bool) async throws {
        let fake = FakePoopalzService()
        let model = model(fake)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await model.createAccount(name: "Ari", handle: "poopalz_ari")
        await fake.holdAnswers(true)
        model.open(URL(string: "https://poopalz.com/p/goneaway")!)
        try await wait { await fake.heldCount >= 1 }
        if leaves { model.finishOnboarding() }
        let (tab, visit) = (model.tab, model.visit)
        await fake.holdAnswers(false)
        try await wait { model.inviteIsDead }
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.tab == tab)
        #expect(model.visit == visit)
        #expect(!model.offersInvite)
        // iOS may close the app before you've been to My Pals.
        #expect(self.model(fake).inviteIsDead)
        if leaves { await model.signOut() } else { model.closeDeadInvite() }
        #expect(!self.model(fake).inviteIsDead)
    }

    @Test func oneReactionEachAndTapAgainToTakeItOff() async throws {
        let model = model()
        await join(model)
        await model.refreshFeed()
        let item = try #require(model.feed.first { $0.id == "d3" })
        try await model.react(to: item, with: "🔥")
        try await model.react(to: item, with: "👏")
        #expect(model.feed.first { $0.id == "d3" }?.reactions.map(\.emoji) == ["👏"])
        try await model.react(to: item, with: "👏")
        #expect(model.feed.first { $0.id == "d3" }?.reactions.isEmpty == true)
    }

    @Test func aPictureIsAReactionYouCanTakeBackOrReport() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        await model.refreshFeed()
        let item = try #require(model.feed.first { $0.id == "d3" })
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 300)).image { $0.fill(CGRect(x: 0, y: 0, width: 900, height: 300)) }
        let png = try #require(Pictures.small(photo))
        #expect(UIImage(data: png)?.size == CGSize(width: 192, height: 192))
        let chosen = try await model.pictures.chosen(.picture(png), about: item.id)
        try await model.react(to: item, with: chosen)
        #expect(model.feed.first { $0.id == "d3" }?.tally(me: model.account?.id).map(\.emoji) == [chosen])
        try await model.react(to: item, with: model.pictures.chosen(.chosen(chosen), about: item.id))
        #expect(model.feed.first { $0.id == "d3" }?.reactions.isEmpty == true)

        // A drawing that couldn't be sent, or couldn't be reacted with, is still there. Once it has gone, the paper is empty.
        let point = PKStrokePoint(location: CGPoint(x: 9, y: 9), timeOffset: 0, size: CGSize(width: 16, height: 16), opacity: 1, force: 1, azimuth: 0, altitude: 0)
        let drawing = PKDrawing(strokes: [PKStroke(ink: PKInk(.monoline), path: PKStrokePath(controlPoints: [point], creationDate: .now))])
        model.pictures.unsent = drawing
        await fake.setOffline(true)
        await #expect(throws: (any Error).self) { try await model.pictures.chosen(.drawing(png), about: item.id) }
        #expect(model.pictures.unsent == drawing)
        await fake.setOffline(false)
        await #expect(throws: (any Error).self) { try await model.pictures.chosen(.drawing(png), about: item.id) { _ in throw PoopalzServiceError.unreachable } }
        #expect(model.pictures.unsent == drawing)
        _ = try await model.pictures.chosen(.drawing(png), about: item.id)
        #expect(model.pictures.unsent.strokes.isEmpty)

        // One from a pal is fetched when it's first looked at.
        await fake.keep(png, as: "theirs")
        #expect(model.pictures["theirs"] == nil)
        await until { model.pictures["theirs"] != nil }
        let theo = try #require(model.pals.first { $0.name == "Theo" })
        try await model.block(theo, report: true, drop: "d3", picture: "theirs")
        #expect(await fake.reportedPictures == ["theirs"])
    }

    /// What the keyboard puts in for a sticker.
    @Test func theFirstPictureInTextIsFound() {
        let sticker = NSTextAttachment(image: UIImage(systemName: "star")!)
        #expect(NSAttributedString(attachment: sticker).firstPicture != nil)
        #expect(NSAttributedString(string: "🦄").firstPicture == nil)
    }

    @Test func aPushTapOpensItsDrop() {
        let model = model()
        model.open(push: PushRoute(userInfo: ["kind": "reaction", "dropId": "d2", "emoji": "🙌"])!)
        #expect(model.tab == .feed)
        #expect(model.focusedDrop == "d2")
    }

    @Test func anOpenedInviteTapOpensMyPals() {
        let model = model()
        model.open(push: PushRoute(userInfo: ["kind": "pal", "invite": "k7qp2xwmab"])!)
        #expect(model.tab == .pals)
        model.open(push: PushRoute(userInfo: ["kind": "pal"])!)
        #expect(model.tab == .feed)
    }

    @Test func aPushAboutAnOldPooLoadsTheFeedDownToIt() async throws {
        let felix = PersonRef(id: "pal-felix", name: "Felix", handle: "felixflushes")
        let feed = (0..<70).map { FeedItem(id: "old\($0)", from: felix, type: .goodOl, at: Date().addingTimeInterval(-Double($0) * 3600), mine: false) }
        let model = model(FakePoopalzService(seed: .init(feed: feed)))
        await join(model)
        func find(_ id: String) async {
            model.open(push: PushRoute(kind: .details, dropID: id))
            for _ in 0..<50 where model.focusedDrop != nil && !model.feed.contains(where: { $0.id == id }) { try? await Task.sleep(for: .milliseconds(100)) }
        }
        await find("old65")
        #expect(model.feed.contains { $0.id == "old65" })
        #expect(model.focusedDrop == "old65")
        // Coming back to the app refreshes the feed too, and it's still there.
        await model.refreshFeed()
        #expect(model.feed.contains { $0.id == "old65" })
        // One that's gone is let go of, so the feed can't jump there later.
        await find("gone")
        #expect(model.focusedDrop == nil)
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
        #expect(try savedLog(of: first).count == 1)
    }

    private func service(for id: String) -> FakePoopalzService {
        FakePoopalzService(seed: .crowd(), account: Account(id: id, name: id, handle: id, inviteCode: "code\(id)", signIns: ["apple"]))
    }

    private func onboarded(_ phone: Phone, on fake: FakePoopalzService = FakePoopalzService(), now: @escaping () -> Date) async throws -> AppModel {
        let model = AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, permission: phone.permission, now: now)
        guard !model.isOnboarded else { return model }
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await model.createAccount(name: "Ari", handle: "poopalz_ari")
        model.finishOnboarding()
        return model
    }

    private func today(_ hour: Int) -> Date { Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date())! }

    private func model(_ phone: Phone, readyMade: Bool = true, on fake: FakePoopalzService = FakePoopalzService()) -> AppModel {
        AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, permission: phone.permission, hasReadyMade: readyMade)
    }

    @Test func aNewAccountIsOfferedPoopingUntilItAnswers() async throws {
        let (phone, fake) = (Phone(), FakePoopalzService())
        let first = model(phone, on: fake)
        await join(first)
        #expect(first.isOnboarded && first.offersPooping)
        await first.letPoopingDropDown()
        #expect(phone.asked == 1)
        first.goingToAddPooping()
        #expect(first.poopingOffer == .add, "the page doesn't change while it's still in front")

        // iOS closed Poopalz while they were in Shortcuts, before it had heard it was in the background.
        let second = model(phone, on: fake)
        #expect(second.offersPooping && !second.isCheckingPoopingOffer, "it's there at once")
        await second.cameToFront()
        #expect(second.offersPooping && second.poopingOffer == .beenToShortcuts && second.dropDown == .shows)
        second.answerPoopingOffer()
        #expect(!second.offersPooping)
        let third = model(phone, on: fake)
        #expect(!third.isCheckingPoopingOffer)
        await third.cameToFront()
        #expect(third.isOnboarded && !third.offersPooping)
    }

    /// The shortcut works from that page, and tapping what it shows leads to the wheel.
    @Test func poopingRunsFromFirstRun() async throws {
        let phone = Phone()
        phone.answered = true
        let model = model(phone)
        await join(model)
        model.poopingPageIsUp = true
        await model.askIfPooping()
        model.open(URL(string: "poopalz://pooping/worked")!)
        await until { model.poopingRun != nil }
        #expect(model.poopingRun == .worked)
        #expect(model.offersPooping && model.poopingOffer == .worked)
        model.open(URL(string: "poopalz://drop")!)
        #expect(!model.offersPooping)
        #expect(model.tab == .wheel)
    }

    /// iOS can close Poopalz on any step, and then take minutes to say whether pings show. They're back on that step meanwhile.
    @Test func aRestartComesBackToTheStepTheyWereOn() async throws {
        for step in [AppModel.PoopingOffer.pings, .add, .beenToShortcuts, .worked] {
            let (phone, fake) = (Phone(), FakePoopalzService())
            phone.answered = step != .pings
            let first = model(phone, on: fake)
            await join(first)
            await until { first.offersPooping }
            if step == .beenToShortcuts || step == .worked { first.wentToAddPooping() }
            if step == .beenToShortcuts {
                first.open(URL(string: "poopalz://pooping/failed")!)
                await until { first.poopingRun != nil }
                #expect(first.poopingRun == .failed)
            }
            if step == .worked {
                await first.askIfPooping()
                first.open(URL(string: "poopalz://pooping/worked")!)
                await until { first.poopingRun != nil }
            }

            phone.holds = true
            let second = model(phone, on: fake)
            let coming = Task { await second.cameToFront() }
            // Past the limit on how long an empty screen may show.
            try await Task.sleep(for: .seconds(3.5))
            #expect(second.dropDown == nil && !second.isCheckingPoopingOffer)
            #expect(second.offersPooping && second.poopingOffer == step)
            #expect(second.poopingDropDown == (step == .pings ? .neverAsked : .shows))
            phone.letGo()
            await coming.value
            #expect(second.offersPooping && second.poopingOffer == step && second.dropDown != nil)
            await second.signOut()
        }
    }

    /// What the phone said before they answered iOS can arrive after what it said since.
    @Test func theirLastWordOnPingsCounts() async throws {
        for yes in [true, false] {
            let phone = Phone()
            (phone.says, phone.holds) = (yes, true)
            let model = model(phone)
            try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
            try await model.createAccount(name: "Ari", handle: "poopalz_ari")
            await until { !phone.held.isEmpty }
            #expect(phone.held.count == 1)
            phone.holds = false
            await model.enableNotifications()
            #expect(model.dropDown == (yes ? .shows : .off) && model.pings == (yes ? .on : .off))
            phone.letGo()
            try await Task.sleep(for: .milliseconds(200))
            #expect(model.dropDown == (yes ? .shows : .off) && model.pings == (yes ? .on : .off))
            model.finishOnboarding()
            #expect(model.offersPooping == yes && !model.isCheckingPoopingOffer)
            await model.signOut()
        }
    }

    /// Coming back to the app asks the phone again, and that answer can be here before the one from their yes.
    @Test func comingBackDoesntLoseAYesToPings() async throws {
        let (phone, fake) = (Phone(), FakePoopalzService())
        let model = model(phone, on: fake)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await model.createAccount(name: "Ari", handle: "poopalz_ari")
        await until { model.pings != nil }
        #expect(model.pings == .neverAsked)
        for registering in [false, true] {
            phone.holds = true
            let first = Task { if registering { await model.noteRegistered(true) } else { await model.enableNotifications() } }
            await until { !phone.held.isEmpty }
            phone.holds = false
            await model.cameToFront()
            #expect(model.pings == .on && model.dropDown == .shows)
            phone.letGo()
            await first.value
            #expect(model.pings == .on && model.dropDown == .shows)
        }
        try await wait { await fake.counted.contains(ProductEvent(rawValue: "pings_on")) }
    }

    @Test func nobodyElseIsOfferedPooping() async throws {
        let phone = Phone()
        phone.answered = true
        let fake = FakePoopalzService()
        let old = model(phone, readyMade: false, on: fake)
        await join(old)
        #expect(!old.offersPooping)
        let later = model(phone, on: fake)
        await later.cameToFront()
        #expect(later.isOnboarded && !later.offersPooping && !later.isCheckingPoopingOffer, "iOS 27 came later")

        await old.signOut()
        let back = model(phone, on: service(for: "u-sam"))
        try await back.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        back.finishOnboarding()
        #expect(back.isOnboarded && !back.offersPooping, "signed in again")
    }

    /// A no to iOS ends it there and then, so the page can't turn up over the app once they turn pings on.
    @Test func aNoToPingsIsANoToPooping() async throws {
        let phone = Phone()
        phone.says = false
        let model = model(phone)
        await join(model)
        #expect(model.offersPooping)
        await model.letPoopingDropDown()
        #expect(!model.offersPooping)
        phone.says = true
        await model.registerForPushIfAllowed()
        #expect(model.dropDown == .shows && !model.offersPooping)
    }

    /// The page goes by what the phone says as first run ends, not by what it said when the account was made.
    @Test func pingsChangedInSettingsDuringFirstRunCount() async throws {
        for on in [true, false] {
            let phone = Phone()
            (phone.answered, phone.says) = (true, !on)
            let model = model(phone)
            try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
            try await model.createAccount(name: "Ari", handle: "poopalz_ari")
            phone.says = on
            await model.cameToFront()
            model.finishOnboarding()
            #expect(model.offersPooping == on)
            #expect(!model.isCheckingPoopingOffer)
            await model.signOut()
        }
    }

    /// Whatever somebody taps while the page is up is what they see. Nobody is in a pal's loo behind it.
    @Test func whatYouTapComesBeforeThePoopingPage() async throws {
        func offered() async -> AppModel {
            let (phone, fake) = (Phone(), FakePoopalzService(seed: .crowd()))
            await fake.setLive(["d1"])
            phone.answered = true
            let model = model(phone, on: fake)
            await join(model)
            #expect(model.offersPooping)
            return model
        }
        let drop = await offered()
        // One that isn't tapped only refreshes.
        await drop.refreshPals()
        await drop.refreshFeed()
        #expect(drop.offersPooping)
        drop.open(push: PushRoute(kind: .drop, dropID: "d1"))
        #expect(!drop.offersPooping && drop.tab == .feed && drop.focusedDrop == "d1")
        await until { drop.visiting != nil }
        #expect(drop.visiting != nil && drop.tab == .wheel && !drop.offersPooping)
        await drop.signOut()

        let opened = await offered()
        opened.open(push: PushRoute(userInfo: ["kind": "pal", "invite": "k7qp2xwmab"])!)
        #expect(!opened.offersPooping && opened.tab == .pals)
        await opened.signOut()

        let invited = await offered()
        invited.open(InviteLink.url(for: "nina4242"))
        #expect(!invited.offersPooping && invited.tab == .pals)
        await until { invited.inviter != nil }
        #expect(invited.inviter != nil)
        await invited.signOut()

        let control = await offered()
        control.openWheel()
        #expect(!control.offersPooping && control.tab == .wheel)
    }

    /// Joining by an invite is part of first run, so the page still comes after it.
    @Test func anInviteTappedDuringFirstRunLeavesThePoopingPage() async throws {
        let phone = Phone()
        phone.answered = true
        let model = model(phone, on: FakePoopalzService(seed: .crowd()))
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await model.createAccount(name: "Ari", handle: "poopalz_ari")
        let before = model.pals.count
        model.open(InviteLink.url(for: "nina4242"))
        await until { model.pals.count > before && model.pendingInvite == nil }
        #expect(model.pals.count > before)
        model.finishOnboarding()
        await until { model.offersPooping }
        #expect(model.offersPooping)
    }

    /// A new iPhone can take minutes to say whether pings show. Nobody's stuck in sign-up or on an empty page meanwhile.
    @Test func aSlowIPhoneHoldsNobodyUpInFirstRun() async throws {
        let phone = Phone()
        phone.takesForever = true
        let model = model(phone)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        let start = ContinuousClock.now
        try await model.createAccount(name: "Ari", handle: "poopalz_ari")
        #expect(model.step == .duo && ContinuousClock.now - start < .seconds(20))
        model.finishOnboarding()
        #expect(model.isCheckingPoopingOffer)
        for _ in 0..<5 where model.isCheckingPoopingOffer { await until { !model.isCheckingPoopingOffer } }
        #expect(model.isOnboarded && !model.isCheckingPoopingOffer && !model.offersPooping)
    }

    /// The next account on this phone doesn't get the last one's page.
    @Test func thePoopingPageGoesWithItsAccount() async throws {
        for way in ["signed out", "deleted", "ended by the server"] {
            let phone = Phone()
            phone.answered = true
            let fake = FakePoopalzService()
            let left = model(phone, on: fake)
            await join(left)
            #expect(left.offersPooping)
            switch way {
            case "signed out": await left.signOut()
            case "deleted": try await left.deleteAccount()
            default:
                await fake.setFailNextDrops(1, with: .api(status: 401, code: "unauthorized", message: "Unknown token."))
                _ = await left.drop(.coffee, to: .all)
            }
            #expect(left.account == nil && left.poopingOffer == nil, "\(way)")
            let next = model(phone, on: service(for: "u-sam"))
            try await next.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
            next.finishOnboarding()
            await next.cameToFront()
            #expect(next.isOnboarded && !next.offersPooping && !next.isCheckingPoopingOffer, "\(way)")
            await next.signOut()
        }
    }

    /// The duo page greets whoever joins before first run ends. After that it's news, also with the "pooping?" page up.
    @Test func aPalWhoJoinsIsSaidOnce() async throws {
        let phone = Phone()
        phone.answered = true
        let fake = FakePoopalzService()
        let model = model(phone, on: fake)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await model.createAccount(name: "Ari", handle: "poopalz_ari")
        for name in ["Sam", "Kim"] { model.inviteSent(try await model.invite(.init(name: name, contact: "\(name)@example.com"))) }
        await fake.palJoins(Pal(id: "pal-one", name: "One", handle: "one"))
        await model.refreshPals()
        #expect(model.justJoined?.name == "One")
        model.finishOnboarding()
        await until { model.offersPooping }
        #expect(model.offersPooping && model.justJoined == nil)
        await fake.palJoins(Pal(id: "pal-two", name: "Two", handle: "two"))
        await model.refreshPals()
        #expect(model.offersPooping && model.justJoined?.name == "Two")
    }

    /// The ready-made shortcut runs this each time a chosen app opens.
    @Test func poopingIsAskedOnceADayAndTryingItDoesntCount() async throws {
        let phone = Phone()
        phone.answered = true
        var clock = today(10)
        await AppModel(api: FakePoopalzService(), tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, permission: phone.permission, now: { clock }).askIfPooping()
        #expect(phone.showedPooping == 0, "signed out")
        let model = try await onboarded(phone, now: { clock })

        await model.tryPooping()
        #expect(phone.showedPooping == 1)
        await model.askIfPooping()
        #expect(phone.showedPooping == 2, "today's ask was still to come")
        await model.askIfPooping()
        #expect(phone.showedPooping == 2)
        #expect(model.poopingRun == nil)

        clock += 24 * 3600
        model.logPrivately(.perfect)
        await model.askIfPooping()
        #expect(phone.showedPooping == 2, "just been")
        clock += 5 * 3600
        phone.says = false
        await model.askIfPooping()
        (phone.says, phone.bannersOff) = (true, true)
        await model.askIfPooping()
        (phone.bannersOff, phone.failsToShow) = (false, true)
        await model.askIfPooping()
        phone.failsToShow = false
        #expect(phone.showedPooping == 2)
        await model.askIfPooping()
        #expect(phone.showedPooping == 3, "an ask nobody could see used nothing up")
    }

    /// The first is the one they know. After that each comes once before any comes again, and what came of it is counted later.
    @Test func poopingChangesItsWordsAndSaysLaterHowEachWent() async throws {
        let phone = Phone()
        phone.answered = true
        let fake = FakePoopalzService()
        // A day the experiment runs.
        var clock = try #require(Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 11, hour: 12)))
        let model = try await onboarded(phone, on: fake, now: { clock })
        func tried() async -> [String] { await fake.counted.map(\.rawValue).filter { $0.hasPrefix("try.") }.sorted() }

        await model.askIfPooping()
        #expect(phone.lines == [.classic])
        for _ in 0..<14 {
            clock += 24 * 3600
            await model.askIfPooping()
        }
        let names = phone.lines.dropFirst().compactMap(\.name)
        #expect(names.count == 14 && Set(names).count == 14)
        #expect(await tried().isEmpty, "nothing leaves the phone until somebody opens Poopalz")

        // The last one is tapped, and a poo follows.
        let last = try #require(names.last)
        model.tappedPooping("pooping-lines")
        model.tappedPooping(last)
        model.tappedPooping(last)
        clock += 10 * 60
        _ = await model.drop(.perfect, to: .all)
        clock += 30 * 60
        await model.cameToFront()
        try await wait { await tried().count == 16 }
        let (all, now) = (await tried(), await fake.shared.map(\.rawValue))
        #expect(all.filter { $0.hasSuffix(".shown") }.count == 14)
        #expect(all.filter { !$0.hasSuffix(".shown") } == ["try.pooping-lines.\(last).logged", "try.pooping-lines.\(last).tapped"])
        #expect(!now.contains { $0.hasPrefix("try.") }, "never as one for PostHog")

        // Pings off: the last line anybody saw takes the blame, once.
        phone.says = false
        for _ in 0..<2 { await model.cameToFront() }
        try await wait { await tried().contains("try.pooping-lines.\(last).off") }
        #expect(await tried().count == 17)
    }

    /// A poo only their private log knows about, and anything while they've turned our counts off, stays on the phone.
    @Test func whatOnlyThePhoneKnowsIsNeverCountedForALine() async throws {
        let phone = Phone()
        phone.answered = true
        let fake = FakePoopalzService()
        var clock = try #require(Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 11, hour: 12)))
        let model = try await onboarded(phone, on: fake, now: { clock })
        func ask() async { clock += 24 * 3600; await model.askIfPooping() }
        await ask()
        await ask()
        clock += 60
        model.logPrivately(.perfect)
        clock += 3600
        await model.cameToFront()
        try await wait { await fake.counted.contains { $0.rawValue.hasSuffix(".shown") } }

        model.telemetry.isOn = false
        await ask()
        model.tappedPooping(phone.lines.last?.name)
        clock += 3600
        model.telemetry.isOn = true
        await model.cameToFront()

        // Turned off and on again before Poopalz was next opened.
        await ask()
        model.telemetry.isOn = false
        model.telemetry.isOn = true
        model.tappedPooping(phone.lines.last?.name)
        _ = await model.drop(.perfect, to: .all)
        clock += 3600
        await model.cameToFront()
        try await Task.sleep(for: .milliseconds(100))
        #expect(await fake.counted.filter { $0.rawValue.hasPrefix("try.") }.count == 1)
    }

    /// PostHog is a new company, so whoever was here before hears about it first.
    @Test func postHogGetsNothingUntilTheyHaveBeenTold() async throws {
        let fake = service(for: "a")
        let model = AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        #expect(model.account != nil && !model.telemetry.told)
        model.telemetry.count(.inviteSent)
        try await wait { await fake.counted.contains(.inviteSent) }
        #expect(await fake.shared.isEmpty)

        model.telemetry.wasTold()
        model.telemetry.count(.inviteAccepted)
        try await wait { await fake.counted.contains(.inviteAccepted) }
        #expect(await fake.shared == [.inviteAccepted])
        #expect(Telemetry(api: fake, defaults: defaults, folder: dir).told, "asked once")
        await model.signOut()
        #expect(!model.telemetry.told, "the next person hasn't been")
    }

    /// Shortcuts comes back to say how "Run it once" went. The run itself went by the usual rules.
    @Test func runningTheShortcutOnceShowsItAndKeepsTodaysAsk() async throws {
        let phone = Phone()
        phone.answered = true
        var clock = today(3)
        let model = try await onboarded(phone, now: { clock })
        (model.tab, model.poopingPageIsUp) = (.me, true)
        func back(_ how: String, _ model: AppModel) async -> AppModel.PoopingRun? {
            model.open(URL(string: "poopalz://pooping/\(how)")!)
            await until { model.poopingRun != nil }
            return model.poopingRun
        }
        #expect(await back("failed", model) == .failed)
        #expect(model.tab == .me)
        model.tryPoopingShortcut()
        #expect(model.poopingRun == nil)
        #expect(await back("worked", model) == .quiet, "a shortcut without the action in it")
        #expect(phone.showedPooping == 0)

        // Too early to ask, so it shows on the way back. iOS closed Poopalz while they took their time over Allow.
        model.tryPoopingShortcut()
        clock += 20 * 60
        let again = try await onboarded(phone, now: { clock })
        again.poopingPageIsUp = true
        await again.askIfPooping()
        #expect(phone.showedPooping == 0)
        #expect(await back("worked", again) == .worked)
        #expect(phone.showedPooping == 1)

        // Time to ask, so it shows as it runs. Then they open Instagram to see it work.
        clock = today(10)
        again.tryPoopingShortcut()
        await again.askIfPooping()
        #expect(await back("worked", again) == .worked)
        #expect(phone.showedPooping == 2)
        await again.askIfPooping()
        #expect(phone.showedPooping == 3)

        // An automation while they look for Allow has had today's ask, and keeps it.
        again.tryPoopingShortcut()
        await again.askIfPooping()
        #expect(await back("worked", again) == .worked)
        #expect(phone.showedPooping == 4)
        await again.askIfPooping()
        #expect(phone.showedPooping == 4)
        again.poopingPageIsUp = false
        #expect(again.poopingRun == nil, "gone with its page")
    }

    /// The shortcut can start Poopalz with nobody looking. Nothing about that may leave the phone.
    @Test func onlyOpeningTheAppTalksToTheServer() async throws {
        let phone = Phone()
        phone.answered = true
        // Signed up, and dropped one with no signal, before iOS closed the app. That launch has a phone and a server of its own,
        // because what it starts can end after the next one has begun.
        let before = FakePoopalzService()
        let earlier = try await onboarded(Phone(), on: before, now: { today(10) })
        await before.setOffline(true)
        _ = await earlier.drop(.coffee, to: .all)
        let fake = FakePoopalzService(account: try #require(earlier.account))
        // An hour on, so the one waiting is due to go again.
        let model = AppModel(api: fake, tokens: MemoryTokenStore("t"), logFile: GutLogFile(url: dir.appendingPathComponent("log.json")), defaults: defaults, permission: phone.permission, now: { today(11) })
        #expect(model.isOnboarded)
        var given: [[OutboxDrop]] = []
        model.handOver = { given.append($0) }
        #expect(!model.isInFront)
        await model.tryPooping()
        await model.askIfPooping()
        #expect(phone.showedPooping == 1, "just been")
        // Longer than anything the run could have put off: a backup of the log waits 3 seconds, and a waiting drop's next try at least one.
        try await Task.sleep(for: .seconds(4))
        #expect(await fake.requestCount == 0)
        #expect(given.isEmpty)
        #expect(model.outbox.items.count == 1)
        #expect(phone.registered == 0)
        #expect(!model.feedLoaded)
        await model.cameToFront()
        #expect(await fake.requestCount > 0)
        #expect(given.first?.count == 1)
        #expect(model.outbox.items.isEmpty)
        #expect(phone.registered == 1)
        #expect(model.feedLoaded)
        #expect(model.dropDown == .shows)
        model.wentAway()
        #expect(!model.isInFront)
    }

    @Test func allowedIsNotEnoughToDropDown() {
        #expect(PushPermission.dropDown(.authorized, alerts: .enabled, style: .banner, summary: .disabled) == .shows)
        #expect(PushPermission.dropDown(.authorized, alerts: .disabled, style: .none, summary: .disabled) == .noBanners)
        #expect(PushPermission.dropDown(.authorized, alerts: .enabled, style: .none, summary: .disabled) == .noBanners)
        #expect(PushPermission.dropDown(.provisional, alerts: .enabled, style: .banner, summary: .disabled) == .noBanners)
        #expect(PushPermission.dropDown(.authorized, alerts: .enabled, style: .banner, summary: .enabled) == .inSummary)
    }

    /// Someone signs in on this phone as `id`, on a service of their own unless there's one to come back to.
    private func signIn(as id: String, on fake: FakePoopalzService? = nil) async throws -> AppModel {
        let model = model(fake ?? service(for: id))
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
        await ari.logSaved()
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

    /// Ari invites Kim and nudges her, makes a drop offline, then signs out.
    @discardableResult private func ariLeavesThingsWaiting(_ fake: FakePoopalzService) async throws -> String {
        let ari = try await signIn(as: "ari", on: fake)
        let invite = try await ari.invite(.init(name: "Kim", contact: "+15550100"))
        ari.inviteSent(invite)
        ari.nudged(try #require(ari.inviteList.first { $0.id == invite.code }))
        await fake.setOffline(true)
        #expect(await ari.drop(.coffee, to: .all).outcome == .queued)
        await ari.signOut()
        await fake.setOffline(false)
        return invite.code
    }

    @Test func signingBackInBringsInviteNamesAndNudges() async throws {
        let fake = service(for: "ari")
        let code = try await ariLeavesThingsWaiting(fake)
        let ari = try await signIn(as: "ari", on: fake)
        let kim = try #require(ari.inviteList.first { $0.id == code })
        #expect(kim.name == "Kim")
        #expect(ari.invited[code]?.contact == "+15550100")
        #expect(!ari.canNudge(kim), "Still once a day")
    }

    /// What was waiting goes by itself a second after signing in, without the app being closed and opened.
    private func sendsItsDrop(_ model: AppModel, _ fake: FakePoopalzService) async -> Bool {
        await until { model.outbox.isEmpty }
        return await fake.dropsMade == 1 && model.outbox.isEmpty
    }

    @Test func signingBackInSendsWhatWasWaiting() async throws {
        let fake = service(for: "ari")
        try await ariLeavesThingsWaiting(fake)
        let ari = try await signIn(as: "ari", on: fake)
        #expect(await sendsItsDrop(ari, fake))
        #expect(ari.log.entries.first?.dropID != nil)
    }

    @Test func aGuestSeesAndSendsNothingOfYours() async throws {
        let (mine, theirs) = (service(for: "ari"), service(for: "guest"))
        let code = try await ariLeavesThingsWaiting(mine)
        let guest = try await signIn(as: "guest", on: theirs)
        #expect(guest.invited.isEmpty)
        #expect(guest.outbox.isEmpty)
        await guest.flushOutbox(force: true)
        #expect(await theirs.dropsMade == 0)
        try await guest.deleteAccount()

        let ari = try await signIn(as: "ari", on: mine)
        #expect(ari.invited[code]?.name == "Kim")
        #expect(await sendsItsDrop(ari, mine))
    }

    @Test func deletingTheAccountLeavesNoInvitesOrDropsBehind() async throws {
        let fake = service(for: "ari")
        try await ariLeavesThingsWaiting(fake)
        try await (try await signIn(as: "ari", on: fake)).deleteAccount()
        #expect(!defaults.dictionaryRepresentation().keys.contains { $0.hasPrefix("poopalz.invited") })
        #expect(!((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).contains { $0.hasPrefix("outbox") })
        let again = try await signIn(as: "ari")
        #expect(again.invited.isEmpty)
        #expect(again.outbox.isEmpty)
    }

    /// The server ended this phone's session, and a drop was what found out.
    @Test func aDropRefusedForSigningInAgainWaitsForItsOwner() async throws {
        _ = try await signIn(as: "ari")
        let ended = model(FakePoopalzService())
        let outcome = await ended.drop(.coffee, to: .all).outcome
        #expect(outcome == .queued)
        #expect(ended.account == nil)
        #expect(ended.words(for: outcome, to: .all) == AppModel.signedOutWords)
        let theirs = service(for: "guest")
        let guest = try await signIn(as: "guest", on: theirs)
        await guest.flushOutbox(force: true)
        #expect(await theirs.dropsMade == 0)
        let mine = service(for: "ari")
        #expect(await sendsItsDrop(try await signIn(as: "ari", on: mine), mine))
    }

    /// Siri can still log a drop. It's in the last person's log, so it's theirs to send.
    @Test func aDropMadeWhileSignedOutWaitsForItsOwner() async throws {
        let ari = try await signIn(as: "ari")
        await ari.signOut()
        #expect(await ari.drop(.coffee, to: .all).outcome == .queued)
        let theirs = service(for: "guest")
        let guest = try await signIn(as: "guest", on: theirs)
        await guest.flushOutbox(force: true)
        #expect(await theirs.dropsMade == 0)
        let mine = service(for: "ari")
        #expect(await sendsItsDrop(try await signIn(as: "ari", on: mine), mine))
    }

    @Test func aDropFromBeforeAnyoneSignedInGoesToTheFirstWhoDoes() async throws {
        #expect(await model().drop(.coffee, to: .all).outcome == .queued)
        let fake = FakePoopalzService()
        let first = model(fake)
        await join(first)
        #expect(await sendsItsDrop(first, fake))
    }

    /// Builds up to 1.0 kept one set for the whole phone.
    @Test func anUpdateKeepsWhatWasWaiting() async throws {
        let ari = try await signIn(as: "ari")
        defaults.set(try JSONEncoder.poopalz.encode(["kim1": AppModel.Invitee(name: "Kim", contact: "+15550100")]), forKey: "poopalz.invited")
        try OutboxFile(url: dir.appendingPathComponent("outbox.json")).save(Outbox(items: [OutboxDrop(id: "c1", type: .coffee, audience: .all, at: Date())]))
        let updated = model(FakePoopalzService(seed: .crowd(), account: ari.account))
        #expect(updated.invited["kim1"]?.name == "Kim")
        #expect(updated.outbox.items.map(\.id) == ["c1"])
        await updated.signOut()
        let guest = try await signIn(as: "guest")
        #expect(guest.invited.isEmpty)
        #expect(guest.outbox.isEmpty)
    }

    /// The phone changes hands while the server is still answering the last person.
    private func aGuestTakesOver(_ model: AppModel, _ fake: FakePoopalzService) async throws {
        try await wait { await fake.heldCount == 1 }
        await model.signOut()
        await fake.setAccount(Account(id: "guest", name: "guest", handle: "guest", inviteCode: "codeguest", signIns: ["apple"]))
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        #expect(model.account?.id == "guest")
        await fake.holdAnswers(false)
    }

    @Test func aLateAnswerNeverBringsTheLastPersonBack() async throws {
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        await fake.setFailNextDrops(1)
        #expect(await model.drop(.coffee, to: .all).outcome == .queued)
        await fake.holdAnswers(true)
        let findable = Task { try await model.setFindable(true) }
        try await aGuestTakesOver(model, fake)
        try await findable.value
        #expect(model.account?.id == "guest")
        #expect(model.outbox.isEmpty)
        await model.flushOutbox(force: true)
        #expect(await fake.dropsMade == 0)
    }

    @Test func anInviteAnsweredLateKeepsItsNameForWhoeverMadeIt() async throws {
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        let ari = try #require(model.account)
        await fake.holdAnswers(true)
        let making = Task { try await model.invite(.init(name: "Kim", contact: "+15550100")) }
        try await aGuestTakesOver(model, fake)
        let invite = try await making.value
        #expect(model.invited.isEmpty)
        await model.signOut()
        await fake.setAccount(ari)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        #expect(model.invited[invite.code]?.name == "Kim")
    }

    @Test func aDropStillGoingOutWhenTheAccountIsDeletedLeavesNothing() async throws {
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        await fake.setFailNextDrops(1)
        await fake.holdAnswers(true)
        let dropping = Task { await model.drop(.coffee, to: .all).outcome }
        try await wait { await fake.heldCount == 1 }
        try await model.deleteAccount()
        await fake.holdAnswers(false)
        _ = await dropping.value
        #expect(!((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).contains { $0.hasPrefix("outbox") })
    }

    /// The app closes before the request leaves the phone.
    @Test func aDropTheAppClosedOnBeforeItLeftStillGoes() async throws {
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        await fake.setFailNextDrops(1)
        await fake.holdAnswers(true)
        let dropping = Task { await model.drop(.coffee, to: .pals(["pal-felix"])) }
        try await wait { await fake.heldCount == 1 }
        await model.logSaved()
        let relaunched = self.model(fake)
        #expect(relaunched.outbox.items.map(\.audience) == [.pals(["pal-felix"])])
        await fake.holdAnswers(false)
        _ = await dropping.value
        await relaunched.flushOutbox(force: true)
        #expect(relaunched.outbox.isEmpty)
        #expect(await fake.dropsMade == 1)
        #expect(relaunched.log.entries.first?.dropID != nil)
    }

    /// The app closes after your pals were told, before it heard so.
    @Test func aDropTheAppClosedOnAfterItArrivedIsNotSentTwice() async throws {
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        await fake.holdAnswers(true)
        let dropping = Task { await model.drop(.coffee, to: .all) }
        try await wait { await fake.heldCount == 1 }
        await model.logSaved()
        let relaunched = self.model(fake)
        #expect(relaunched.outbox.count == 1)
        await relaunched.flushOutbox(force: true)
        #expect(relaunched.outbox.isEmpty)
        #expect(await fake.dropsMade == 1)
        #expect(relaunched.log.entries.first?.dropID != nil)
        await fake.holdAnswers(false)
        _ = await dropping.value
    }

    /// A guard: saving a drop before it's sent must not make it look stuck.
    @Test func aDropOnItsWayIsNotShownAsWaiting() async throws {
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        await fake.holdAnswers(true)
        let dropping = Task { await model.drop(.coffee, to: .all).outcome }
        try await wait { await fake.heldCount == 1 }
        #expect(model.outbox.isEmpty)
        await model.flushOutbox(force: true)
        await fake.holdAnswers(false)
        #expect(await dropping.value == .sent(recipients: 3))
        #expect(model.outbox.isEmpty)
        #expect(self.model(fake).outbox.isEmpty, "Nothing is left to send again")
        #expect(await fake.dropsMade == 1)
    }

    /// A guard: a drop saved before it's sent must go again when the server refuses it.
    @Test func aDropThatCanNeverGoIsNotKept() async throws {
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        await fake.setFailNextDrops(1, with: .api(status: 400, code: "not_a_pal", message: "You can only drop on your pals."))
        guard case .loggedOnly = await model.drop(.coffee, to: .all).outcome else { Issue.record("It was kept"); return }
        #expect(self.model(fake).outbox.isEmpty)
    }

    /// Setting the next retry used to cancel the one still sending, which then looked like being offline.
    @Test func anotherDropDoesNotInterruptARetry() async throws {
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        await fake.setFailNextDrops(1)
        #expect(await model.drop(.coffee, to: .all).outcome == .queued)
        let first = try #require(model.outbox.items.first?.id)
        await fake.holdAnswers(true)
        // The first retry comes by itself after five seconds.
        for _ in 0..<150 where await fake.heldCount == 0 { try await Task.sleep(for: .milliseconds(100)) }
        #expect(await fake.heldCount == 1)
        await fake.setOffline(true)
        let second = Task { await model.drop(.giant, to: .all) }
        try await wait { model.log.count == 2 }
        await fake.setOffline(false)
        await fake.holdAnswers(false)
        _ = await second.value
        await until { !model.outbox.items.contains { $0.id == first } }
        #expect(!model.outbox.items.contains { $0.id == first })
    }

    /// The old session's "signed out" comes after the same person has signed back in.
    @Test func aLateSignedOutAnswerLeavesTheNewSignInAlone() async throws {
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        let ari = model.account
        await fake.setFailNextDrops(1, with: .api(status: 401, code: "unauthorized", message: "Unknown token."))
        await fake.holdAnswers(true)
        let dropping = Task { await model.drop(.coffee, to: .all).outcome }
        try await wait { await fake.heldCount == 1 }
        await model.signOut()
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        await fake.holdAnswers(false)
        #expect(await dropping.value == .queued)
        #expect(model.account?.id == ari?.id, "Still signed in")
        await model.flushOutbox(force: true)
        #expect(await sendsItsDrop(model, fake))
    }

    /// The answer comes while nobody is signed in, or while a guest is.
    @Test(arguments: [false, true]) func signingOutWhileOneIsSentStillLinksIt(_ guestIsHere: Bool) async throws {
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        await fake.holdAnswers(true)
        let dropping = Task { await model.drop(.coffee, to: .all, says: Says(words: "Worth the wait")).dropID }
        try await wait { await fake.heldCount == 1 }
        await model.signOut()
        if guestIsHere { try await signsIn("guest", model, fake) }
        await fake.holdAnswers(false)
        let sent = try #require(await dropping.value)
        #expect(model.ownWords.isEmpty, "Ari's words are left for whoever is next")
        if guestIsHere {
            #expect(model.log.count == 0)
            await model.signOut()
        }
        try await signsIn("ari", model, fake)
        #expect(model.log.entries.map(\.dropID) == [sent])
        await model.flushOutbox(force: true)
        #expect(await fake.dropsMade == 1)
        await model.logSaved()
        #expect(self.model(fake).log.entries.map(\.dropID) == [sent], "It's saved")
    }

    /// Signing in to an account you already had moves the outbox and the log there, with the answer still to come.
    @Test(arguments: [false, true]) func oneThatArrivedBeforeItsAccountMovedIsNotSentAgain(_ signsOutToo: Bool) async throws {
        let old = Account(id: "old", name: "Ari", handle: "ari-7k2", inviteCode: "code1234")
        defaults.set(try JSONEncoder.poopalz.encode(old), forKey: "poopalz.account")
        let fake = FakePoopalzService(seed: .crowd(), account: old)
        let model = model(fake)
        await fake.holdAnswers(true)
        let dropping = Task { await model.drop(.coffee, to: .all, says: Says(words: "Worth the wait")).dropID }
        try await wait { await fake.heldCount == 1 }
        try await signsIn("ari", model, fake)
        if signsOutToo { await model.signOut() }
        await fake.holdAnswers(false)
        let sent = try #require(await dropping.value)
        #expect(model.ownWords == (signsOutToo ? [] : ["Worth the wait"]))
        #expect(model.feed.contains { $0.id == sent } != signsOutToo)
        if signsOutToo { try await signsIn("ari", model, fake) }
        await model.flushOutbox(force: true)
        #expect(await fake.dropsMade == 1)
        #expect(model.outbox.isEmpty)
        #expect(model.log.entries.map(\.dropID) == [sent])
    }

    @Test func yourWordsAreRememberedWhenYourAccountMovesAndTheTryFails() async throws {
        let old = Account(id: "old", name: "Ari", handle: "ari-7k2", inviteCode: "code1234")
        defaults.set(try JSONEncoder.poopalz.encode(old), forKey: "poopalz.account")
        let fake = FakePoopalzService(seed: .crowd(), account: old)
        let model = model(fake)
        await fake.holdAnswers(true)
        await fake.setFailNextDrops(1)
        let dropping = Task { await model.drop(.coffee, to: .all, says: Says(words: "Worth the wait")).outcome }
        try await wait { await fake.heldCount == 1 }
        try await signsIn("ari", model, fake)
        await fake.holdAnswers(false)
        #expect(await dropping.value == .queued)
        #expect(model.ownWords == ["Worth the wait"])
        await model.flushOutbox(force: true)
        #expect(await fake.dropsMade == 1)
        #expect(model.outbox.isEmpty)
    }

    /// Who is signed in when the 🚨's answer comes.
    enum Next: CaseIterable { case nobody, guest, ari }

    @Test(arguments: Next.allCases, [false, true]) func aWarningAndWhatItBecameAreOnePooAfterSigningOut(_ next: Next, _ fails: Bool) async throws {
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        await fake.holdAnswers(true)
        if fails { await fake.setFailNextDrops(1) }
        let warning = Task { await model.drop(.warning, to: .all).dropID }
        try await wait { await fake.heldCount == 1 }
        let landing = Task { await model.drop(.pizza, to: .all).dropID }
        try await wait { model.log.entries.map(\.type) == [.pizza] }
        await model.signOut()
        if next == .guest { try await signsIn("guest", model, fake) }
        if next == .ari { try await signsIn("ari", model, fake) }
        await fake.holdAnswers(false)
        let warned = await warning.value
        #expect((warned == nil) == fails)
        _ = await landing.value
        if next == .guest {
            await model.flushOutbox(force: true)
            #expect(model.log.count == 0)
            #expect(model.outbox.isEmpty)
            await model.signOut()
        }
        if next != .ari { try await signsIn("ari", model, fake) }
        await model.flushOutbox(force: true)
        #expect(model.outbox.isEmpty)
        let mine = try await fake.feed(before: nil, limit: 50).items.filter(\.mine)
        #expect(mine.map(\.type) == [.pizza])
        #expect(model.log.entries.map(\.type) == [.pizza])
        #expect(model.log.entries.map(\.dropID) == mine.map(\.id))
    }

    private func mine(_ fake: FakePoopalzService) async throws -> [FeedItem] {
        try await fake.feed(before: nil, limit: 50).items.filter(\.mine)
    }

    /// The app closes with the 🚨's answer still to come, so all that's left is what was saved.
    @Test(arguments: [false, true]) func aWarningThatBecameSomethingIsOnePooWhenTheAppClosesFirst(_ fails: Bool) async throws {
        let fake = service(for: "ari")
        let closing = try await signIn(as: "ari", on: fake)
        var given: [OutboxDrop] = []
        closing.handOver = { given = $0 }
        await fake.holdAnswers(true)
        if fails { await fake.setFailNextDrops(1) }
        Task { await closing.drop(.warning, to: .pals(["pal-maya"]), says: Says(words: "Pray for me")) }
        try await wait { await fake.heldCount == 1 }
        Task { await closing.drop(.pizza, to: .pals([])) }
        try await wait { closing.log.entries.map(\.type) == [.pizza] && given.map(\.type) == [.pizza] }
        await closing.logSaved()
        #expect(given.first?.audience == .pals(["pal-maya"]) && given.first?.says?.words == "Pray for me")
        await fake.loseAnswers()

        let opened = model(fake)
        await opened.flushOutbox(force: true)
        #expect(opened.outbox.isEmpty)
        let sent = try await mine(fake)
        #expect(sent.map(\.type) == [.pizza])
        #expect(sent.map(\.words) == ["Pray for me"])
        #expect(opened.log.entries.map(\.type) == [.pizza])
        #expect(opened.log.entries.map(\.dropID) == sent.map(\.id))
        opened.deletePoo(try #require(opened.log.entries.first?.id))
        try await wait { try! await self.mine(fake).isEmpty }
    }

    @Test func aWarningAloneAndTwoPoosStayWhatTheyAreWhenTheAppCloses() async throws {
        let fake = service(for: "ari")
        let closing = try await signIn(as: "ari", on: fake)
        await fake.holdAnswers(true)
        await fake.setFailNextDrops(1)
        Task { await closing.drop(.coffee, to: .all, says: Says(words: "first")) }
        try await wait { await fake.heldCount == 1 }
        Task { await closing.drop(.warning, to: .all, says: Says(words: "second")) }
        try await wait { closing.log.count == 2 }
        await closing.logSaved()
        await fake.loseAnswers()
        let opened = model(fake)
        await opened.flushOutbox(force: true)
        #expect(await fake.said.map(\.words) == ["first", "second"])
        #expect(try await mine(fake).map(\.type) == [.warning, .coffee])
    }

    /// iOS sends what it became while the 🚨's answer is still to come.
    @Test(arguments: [false, true]) func whatIOSSentWhileTheWarningWasOnItsWayIsNotSentAgain(_ fails: Bool) async throws {
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        var given: [OutboxDrop] = []
        model.handOver = { given = $0 }
        await fake.holdAnswers(true)
        if fails { await fake.setFailNextDrops(1) }
        let warning = Task { await model.drop(.warning, to: .all).outcome }
        try await wait { await fake.heldCount == 1 }
        let landing = Task { await model.drop(.pizza, to: .all).dropID }
        try await wait { given.map(\.type) == [.pizza] }
        let copy = try #require(given.first)
        let sending = Task { try await fake.sendDrop(type: copy.type, to: copy.audience, clientID: copy.id, at: copy.at, live: nil, too: nil, loo: nil, says: copy.says ?? Says(), brewed: copy.brewed) }
        try await wait { await fake.heldCount == 2 }
        let landed = try #require(try await mine(fake).first)
        await model.iPhoneSent(IPhoneSends.label(copy), answer: try JSONEncoder.poopalz.encode(["drop": Drop(id: landed.id, type: .pizza, at: landed.at, recipientCount: 3)]))
        await fake.holdAnswers(false)
        _ = try await sending.value
        #expect(await warning.value == .sent(recipients: 3))
        #expect(await landing.value == landed.id)
        #expect(try await mine(fake).map(\.type) == [.pizza])
        #expect(model.feed.filter(\.mine).map(\.type) == [.pizza])
        #expect(model.outbox.isEmpty && given.isEmpty)
    }

    /// Whoever you pick again hears, even if they heard the 🚨. That takes the 🚨's id and a key of its own.
    @Test func whoeverYouPickAgainStillHearsWhatAWarningOnItsWayBecame() async throws {
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        var given: [[OutboxDrop]] = []
        model.handOver = { given.append($0) }
        await fake.holdAnswers(true)
        let warning = Task { await model.drop(.warning, to: .all).dropID }
        try await wait { await fake.heldCount == 1 }
        let landing = Task { await model.drop(.pizza, to: .all).dropID }
        try await wait { given.last?.map(\.type) == [.pizza] }
        await fake.holdAnswers(false)
        let warned = try #require(await warning.value)
        #expect(await landing.value == warned)
        let last = try #require(given.last { !$0.isEmpty })
        #expect(last.map(\.brewed) == [warned])
        #expect(last.first?.id != given.first?.first?.id)
        #expect(given.allSatisfy { $0.count <= 1 }, "iOS never has both")
    }

    /// Siri can say how it ended after you've signed out, while the 🚨 waits or is still on its way.
    @Test(arguments: [false, true]) func aWarningLandedThroughSiriAfterSigningOutIsOnePoo(_ onItsWay: Bool) async throws {
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        if onItsWay { await fake.holdAnswers(true) } else { await fake.setFailNextDrops(1) }
        let warning = Task { await model.drop(.warning, to: .all).outcome }
        if onItsWay { try await wait { await fake.heldCount == 1 } } else { #expect(await warning.value == .queued) }
        await model.signOut()
        #expect(await model.drop(.pizza, to: .all).outcome == .queued)
        await fake.holdAnswers(false)
        _ = await warning.value
        try await signsIn("ari", model, fake)
        await model.flushOutbox(force: true)
        #expect(model.outbox.isEmpty)
        let sent = try await mine(fake)
        #expect(sent.map(\.type) == [.pizza])
        #expect(model.log.entries.map(\.dropID) == sent.map(\.id))
    }

    /// The 🚨 gets there while the log is still being saved with what it became, which nobody has sent.
    @Test func aLandingAfterSigningOutIsNotSaidToBeSentBecauseItsWarningWas() async throws {
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        await fake.holdAnswers(true)
        let warning = Task { await model.drop(.warning, to: .all).outcome }
        try await wait { await fake.heldCount == 1 }
        await model.signOut()
        logFiles.shut()
        let landing = Task { await model.drop(.pizza, to: .all).outcome }
        try await wait { model.log.entries.map(\.type) == [.pizza] }
        await fake.holdAnswers(false)
        try await wait { model.log.entries.first?.dropID != nil }
        logFiles.open()
        #expect(await landing.value == .queued)
        _ = await warning.value
    }

    @Test(arguments: [false, true]) func aWarningOnItsWayWhenItsAccountMovesIsOnePoo(_ fails: Bool) async throws {
        let old = Account(id: "old", name: "Ari", handle: "ari-7k2", inviteCode: "code1234")
        defaults.set(try JSONEncoder.poopalz.encode(old), forKey: "poopalz.account")
        let fake = FakePoopalzService(seed: .crowd(), account: old)
        let model = model(fake)
        await fake.holdAnswers(true)
        if fails { await fake.setFailNextDrops(1) }
        let warning = Task { await model.drop(.warning, to: .all).dropID }
        try await wait { await fake.heldCount == 1 }
        try await signsIn("ari", model, fake)
        let landing = Task { await model.drop(.pizza, to: .all).dropID }
        try await wait { model.log.entries.map(\.type) == [.pizza] }
        await fake.holdAnswers(false)
        _ = await warning.value
        let landed = try #require(await landing.value)
        await model.flushOutbox(force: true)
        #expect(model.outbox.isEmpty)
        #expect(try await mine(fake).map(\.id) == [landed])
        #expect(try await mine(fake).map(\.type) == [.pizza])
        #expect(model.log.entries.map(\.dropID) == [landed])
    }

    /// What's kept on this phone for someone: who they invited, and their unsent drops.
    private func keeps(_ id: String) -> Bool {
        defaults.object(forKey: "poopalz.invited.\(id)") != nil || FileManager.default.fileExists(atPath: dir.appendingPathComponent("outbox-\(id).json").path)
    }

    @Test func anAccountDeletedOnAnotherPhoneLeavesNothingHere() async throws {
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        _ = try await model.invite(.init(name: "Kim", contact: "+15550100"))
        await fake.setFailNextDrops(1)
        #expect(await model.drop(.coffee, to: .all).outcome == .queued)
        #expect(keeps("ari"))
        await fake.deleteElsewhere("ari")
        await model.refreshFeed()
        #expect(model.account == nil)
        await until { !keeps("ari") }
        #expect(!keeps("ari"))
    }

    /// Signed out here first, so this phone has no session left to be refused.
    @Test func anAccountDeletedAfterSigningOutHereLeavesNothingEither() async throws {
        let fake = service(for: "ari")
        try await ariLeavesThingsWaiting(fake)
        #expect(keeps("ari"))
        await fake.deleteElsewhere("ari")
        await model(fake).forgetDeletedAccounts()
        #expect(!keeps("ari"))
    }

    /// A guard against forgetting too much.
    @Test func signingOutKeepsThingsUntilTheServerSaysTheAccountIsGone() async throws {
        let fake = service(for: "ari")
        try await ariLeavesThingsWaiting(fake)
        let model = model(fake)
        await model.forgetDeletedAccounts()
        #expect(keeps("ari"))
        await fake.deleteElsewhere("ari")
        await fake.setOffline(true)
        await model.forgetDeletedAccounts()
        #expect(keeps("ari"), "Offline says nothing")
    }

    private var mainLog: GutLogFile { GutLogFile(url: dir.appendingPathComponent("log.json")) }

    /// Someone's log as it's saved: the main file is its owner's, and everyone else's is on a shelf.
    private func savedLog(of id: String) throws -> GutLog {
        try (defaults.string(forKey: "poopalz.logOwner") == id ? mainLog : mainLog.shelf(for: id)).load()
    }

    /// Whether anything of someone's private log is on this phone: in the main file, on their shelf, or what the backup
    /// remembers.
    private func keepsLog(of id: String) -> Bool {
        (defaults.string(forKey: "poopalz.logOwner") == id && mainLog.exists) || mainLog.shelf(for: id).exists
            || defaults.object(forKey: "poopalz.backup.\(id)") != nil
    }

    /// Ari logs one and it's backed up. Ari has invited nobody and has nothing waiting, so only the log is kept.
    private func ariLogsOne(_ fake: FakePoopalzService) async throws -> AppModel {
        let ari = try await signIn(as: "ari", on: fake)
        ari.logPrivately(.goodOl)
        await ari.syncLog()
        await until { defaults.object(forKey: "poopalz.backup.ari") != nil }
        #expect(keepsLog(of: "ari"))
        return ari
    }

    @Test func aLogGoesWhenItsAccountIsDeletedOnAnotherPhone() async throws {
        let fake = service(for: "ari")
        let ari = try await ariLogsOne(fake)
        await fake.deleteElsewhere("ari")
        await ari.refreshFeed()
        #expect(ari.account == nil)
        await until { !keepsLog(of: "ari") }
        #expect(!keepsLog(of: "ari"))
        #expect(ari.log.count == 0)
        #expect(model(fake).log.count == 0, "Nor after opening the app again")
    }

    @Test func aLogGoesWhenItsAccountIsDeletedAfterSigningOutHere() async throws {
        let fake = service(for: "ari")
        await (try await ariLogsOne(fake)).signOut()
        await fake.deleteElsewhere("ari")
        let model = model(fake)
        let export = try LogDocuments.write(log: model.log, name: "Ari")
        await model.forgetDeletedAccounts()
        #expect(!keepsLog(of: "ari"))
        #expect(model.log.count == 0)
        #expect(!FileManager.default.fileExists(atPath: export.pdf.path))
    }

    @Test func aDeletedAccountsLogGoesFromItsShelfAndTheGuestsStays() async throws {
        await (try await ariLogsOne(service(for: "ari"))).signOut()
        let theirs = service(for: "guest")
        let guest = try await signIn(as: "guest", on: theirs)
        guest.logPrivately(.coffee)
        await guest.syncLog()
        #expect(try savedLog(of: "ari").count == 1)
        await theirs.deleteElsewhere("ari")
        await guest.forgetDeletedAccounts()
        #expect(!keepsLog(of: "ari"))
        #expect(guest.log.entries.map(\.type) == [.coffee])
        #expect(try savedLog(of: "guest").count == 1)
        #expect(keepsLog(of: "guest"))
        #expect(guest.backup.status == .saved, "The guest's backup still says it's saved")
    }

    /// Someone signs in between the question and its answer, which moves Ari's log to its shelf.
    @Test func whoeverSignsInWhileTheAppIsAskingKeepsTheirLog() async throws {
        let fake = service(for: "ari")
        let model = try await ariLogsOne(fake)
        await model.signOut()
        await fake.deleteElsewhere("ari")
        await fake.holdAnswers(true)
        let asking = Task { await model.forgetDeletedAccounts() }
        for _ in 0..<200 where await fake.heldCount == 0 { try await Task.sleep(for: .milliseconds(10)) }
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await model.createAccount(name: "Sam", handle: "sam_s")
        model.logPrivately(.coffee)
        await fake.holdAnswers(false)
        await asking.value
        #expect(!keepsLog(of: "ari"))
        #expect(model.log.entries.map(\.type) == [.coffee])
        await model.logSaved()
        #expect(try savedLog(of: #require(model.account?.id)).count == 1)
    }

    /// A guard: signing out, and an answer that never came, keep the log.
    @Test func aLogStaysUntilTheServerSaysItsAccountIsGone() async throws {
        let fake = service(for: "ari")
        await (try await ariLogsOne(fake)).signOut()
        let model = model(fake)
        await model.forgetDeletedAccounts()
        #expect(model.log.count == 1)
        await fake.deleteElsewhere("ari")
        await fake.setOffline(true)
        await model.forgetDeletedAccounts()
        #expect(model.log.count == 1, "Offline says nothing")
        #expect(keepsLog(of: "ari"))
    }

    /// A developer's own API and the real one don't know each other's accounts, whichever the app is on now.
    @Test func anotherServersNoErasesNothing() async throws {
        let fake = service(for: "ari")
        await (try await ariLogsOne(fake)).signOut()
        await fake.deleteElsewhere("ari")
        model(fake).noteAPI(URL(string: "http://localhost:8787")!)
        let model = model(fake)
        model.noteAPI(AppConfig.defaultAPIBase)
        await model.forgetDeletedAccounts()
        #expect(model.log.count == 1)
        #expect(keepsLog(of: "ari"))
    }

    @Test func signingOutLeavesNoExportBehind() async throws {
        let ari = try await ariLogsOne(service(for: "ari"))
        let files = try LogDocuments.write(log: ari.log, name: "Ari")
        await ari.signOut()
        #expect(!FileManager.default.fileExists(atPath: files.pdf.path))
        #expect(!FileManager.default.fileExists(atPath: files.csv.path))
        #expect(ari.log.count == 1, "The log itself stays")
    }

    /// A guard: the server deletes an account from before sign-in once it's folded into another, so its "no" isn't about
    /// the log, which has no owner yet.
    @Test func aLogStaysWhenAnAccountFromBeforeSignInIsGone() async throws {
        defaults.set(try JSONEncoder.poopalz.encode(Account(id: "old", name: "Ari", handle: "ari-7k2", inviteCode: "code1234")), forKey: "poopalz.account")
        defaults.set(Data("{}".utf8), forKey: "poopalz.invited.old")
        var log = GutLog()
        log.add(GutLogEntry(type: .goodOl, at: Date()))
        try mainLog.save(log)
        let fake = service(for: "ari")
        await fake.deleteElsewhere("old")
        let model = model(fake)
        await model.signOut()
        await model.forgetDeletedAccounts()
        #expect(defaults.object(forKey: "poopalz.invited.old") == nil, "It did ask, and heard no")
        #expect(model.log.count == 1)
        #expect(try mainLog.load().count == 1)
    }

    // MARK: One phone, two people

    private func signsIn(_ id: String, _ model: AppModel, _ fake: FakePoopalzService) async throws {
        await fake.setAccount(Account(id: id, name: id, handle: id, inviteCode: "code\(id)", signIns: ["apple"]))
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        #expect(model.account?.id == id)
    }

    /// Ari leaves while the server is still answering about Ari's backup. A guest signs in and logs a coffee before it does.
    private func aGuestLogsOneBeforeTheBackupAnswers(_ model: AppModel, _ fake: FakePoopalzService) async throws {
        try await wait { await fake.heldBackupCount > 0 }
        await model.signOut()
        try await signsIn("guest", model, fake)
        model.logPrivately(.coffee)
        // Not waited for: the answers are still held.
        Task { await model.syncLog() }
        try await Task.sleep(for: .milliseconds(50))
        await fake.holdBackups(false)
    }

    /// The guest's own backup started, with a key this phone has, and holds only the guest's log.
    private func expectTheGuestIsBackedUp(_ model: AppModel, _ fake: FakePoopalzService) async throws {
        await until { model.backup.status == .saved }
        await model.syncLog()
        #expect(model.backup.status == .saved)
        #expect(model.log.entries.map(\.type) == [.coffee])
        let key = model.backup.keyToCopy(accountID: "guest")
        #expect(key != nil, "The guest has no key of their own")
        #expect(await fake.lockedLog(of: "guest") != nil)
        #expect(key != model.backup.keyToCopy(accountID: "ari"), "The guest's log is locked with Ari's key")
    }

    @Test func aFirstBackupNeverTakesTheNextPersonsLog() async throws {
        let fake = service(for: "ari")
        await fake.holdBackups(true)
        let model = try await signIn(as: "ari", on: fake)
        model.logPrivately(.goodOl)
        Task { await model.syncLog() }
        try await aGuestLogsOneBeforeTheBackupAnswers(model, fake)
        try await expectTheGuestIsBackedUp(model, fake)
    }

    /// The save goes out as the guest, who has no backup, so the server says no. Reading again finds none, which isn't Ari
    /// turning it off.
    @Test func aBackupStaysOnWhenSomeoneElseSignsInWhileItSaves() async throws {
        let fake = service(for: "ari")
        let model = try await ariLogsOne(fake)
        let before = await fake.lockedLog(of: "ari")
        #expect(before != nil)
        await fake.holdBackups(true)
        model.logPrivately(.pizza)
        Task { await model.syncLog() }
        try await aGuestLogsOneBeforeTheBackupAnswers(model, fake)
        try await expectTheGuestIsBackedUp(model, fake)
        #expect(!model.backup.isOff(accountID: "ari"), "Ari's backup was turned off")
        await model.signOut()
        try await signsIn("ari", model, fake)
        await until { model.backup.status == .saved }
        await model.syncLog()
        #expect(model.backup.status == .saved)
        #expect(model.log.entries.map(\.type) == [.goodOl, .pizza])
        #expect(await fake.lockedLog(of: "ari")?.keyId == before?.keyId)
    }

    /// Ari said yes to deleting it, so Ari's goes and the guest's stays.
    @Test func turningABackupOffIsOnlyEverForWhoeverAsked() async throws {
        let fake = service(for: "ari")
        let model = try await ariLogsOne(fake)
        await fake.holdBackups(true)
        let turningOff = Task { try? await model.turnOffBackup() }
        try await aGuestLogsOneBeforeTheBackupAnswers(model, fake)
        await turningOff.value
        #expect(await fake.lockedLog(of: "ari") == nil, "Ari asked for the backup to go, and it's still there")
        #expect(model.backup.isOff(accountID: "ari"))
        #expect(model.backup.status != .off, "The guest's backup says it's off")
        try await expectTheGuestIsBackedUp(model, fake)
    }

    @Test func startingABackupOverIsOnlyEverForWhoeverAsked() async throws {
        let fake = service(for: "ari")
        await fake.setLockedLog(LockedLog(version: 1, keyId: "0123456789abcdef", blob: "AQ"))
        let model = try await signIn(as: "ari", on: fake)
        await until { model.backup.status == .needsKey }
        #expect(model.backup.status == .needsKey)
        await fake.holdBackups(true)
        let startingOver = Task { try? await model.startBackupOver(losing: 1) }
        // It reads the backup, then swaps it. The swap is on its way when the guest signs in.
        try await wait { await fake.heldBackupCount == 1 }
        await fake.letBackupsGo()
        try await aGuestLogsOneBeforeTheBackupAnswers(model, fake)
        await startingOver.value
        let aris = await fake.lockedLog(of: "ari")
        #expect(aris?.version == 2)
        #expect(aris?.keyId != "0123456789abcdef", "Ari's old backup is still there")
        try await expectTheGuestIsBackedUp(model, fake)
        await model.signOut()
        try await signsIn("ari", model, fake)
        await until { model.backup.status == .saved }
        #expect(model.backup.status == .saved, "Ari's phone can't open the backup it made")
    }

    /// A sync stops when you sign out, so the key was never tried and there's nothing to say about it.
    @Test(arguments: [true, false]) func aPastedKeyIsOnlyJudgedForWhoeverPastedIt(_ stays: Bool) async throws {
        let fake = service(for: "ari")
        await fake.setLockedLog(LockedLog(version: 1, keyId: "0123456789abcdef", blob: "AQ"))
        let model = try await signIn(as: "ari", on: fake)
        await until { model.backup.status == .needsKey }
        #expect(model.backup.status == .needsKey)
        await fake.holdBackups(true)
        let key = String(repeating: "A", count: 43)
        let pasting = model.pasteBackupKey(key)
        try await wait { await fake.heldBackupCount > 0 }
        if !stays { await model.signOut() }
        await fake.holdBackups(false)
        #expect(await pasting.value == (stays ? .forAnotherLog : .taken))
        #expect(await model.pasteBackupKey("not a key").value == (stays ? .notAKey : .taken))
    }

    /// Signing out stops a backup that's going, so signing back in starts another.
    @Test func signingBackInAsTheSamePersonFinishesTheBackup() async throws {
        let fake = service(for: "ari")
        await fake.holdBackups(true)
        let model = try await signIn(as: "ari", on: fake)
        model.logPrivately(.goodOl)
        Task { await model.syncLog() }
        try await wait { await fake.heldBackupCount > 0 }
        await model.signOut()
        try await signsIn("ari", model, fake)
        await fake.holdBackups(false)
        await until { model.backup.status == .saved }
        #expect(model.backup.status == .saved)
        #expect(await fake.lockedLog(of: "ari") != nil)
    }

    /// Nothing in the app's folder can be made, changed or moved, as when the phone is full.
    private func whileNothingCanBeSaved(_ work: () async throws -> Void) async throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path) }
        #expect(throws: (any Error).self) { try Data().write(to: dir.appendingPathComponent("probe")) }
        try await work()
    }

    @Test func aFullPhoneNeverShowsYourLogToTheNextPerson() async throws {
        let fake = service(for: "ari")
        let model = try await ariLogsOne(fake)
        await model.signOut()
        try await whileNothingCanBeSaved {
            try await signsIn("guest", model, fake)
            #expect(model.log.count == 0, "The guest sees Ari's log")
            model.logPrivately(.coffee)
            #expect(model.log.entries.map(\.type) == [.coffee])
            await model.logSaved()
            #expect(model.logUnsaved)
            await model.signOut()
            try await signsIn("ari", model, fake)
            #expect(model.log.entries.map(\.type) == [.goodOl], "Ari's log has the guest's drop in it")
            await model.signOut()
            try await signsIn("guest", model, fake)
            #expect(model.log.entries.map(\.type) == [.coffee], "The guest's drop is gone")
        }
        // Coming back to the app once there's room again.
        await model.syncLog()
        #expect(try savedLog(of: "guest").entries.map(\.type) == [.coffee])
        #expect(try savedLog(of: "ari").entries.map(\.type) == [.goodOl])
    }

    @Test func openingAFullPhoneAgainShowsOnlyYourOwnLog() async throws {
        let fake = service(for: "ari")
        await (try await ariLogsOne(fake)).signOut()
        try await whileNothingCanBeSaved {
            try await signsIn("guest", model(fake), fake)
            let opened = model(fake)
            #expect(opened.account?.id == "guest")
            #expect(opened.log.count == 0, "The guest sees Ari's log")
            await opened.syncLog()
            #expect(opened.log.count == 0)
        }
        let later = model(fake)
        await later.signOut()
        try await signsIn("ari", later, fake)
        #expect(later.log.entries.map(\.type) == [.goodOl])
    }

    @Test func aDropThatCannotBeSavedSaysSo() async throws {
        let fake = service(for: "ari")
        let model = try await ariLogsOne(fake)
        try await whileNothingCanBeSaved {
            let outcome = await model.drop(.pizza, to: .all).outcome
            #expect(model.words(for: outcome, to: .all).contains("couldn't save"))
        }
        await model.syncLog()
        #expect(try savedLog(of: "ari").count == 2)
        #expect(!model.words(for: .queued, to: .all).contains("couldn't save"))
    }

    /// A log that can't be read, damaged or not, may still be worth something to someone.
    @Test func aLogThatCannotBeReadIsNeverWrittenOver() async throws {
        let fake = service(for: "ari")
        await (try await ariLogsOne(fake)).signOut()
        let broken = Data("{\"entries\": [{\"bro".utf8)
        try broken.write(to: mainLog.url)
        let ari = try await signIn(as: "ari", on: fake)
        ari.logPrivately(.pizza)
        await ari.logSaved()
        #expect(try savedLog(of: "ari").entries.map(\.type).contains(.pizza))
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        #expect(files.contains { (try? Data(contentsOf: $0)) == broken })
    }

    /// Ari is on this phone with two logged.
    private func ariIsHere(_ fake: FakePoopalzService) async throws -> AppModel {
        defaults.set("ari", forKey: "poopalz.logOwner")
        defaults.set("ari", forKey: "poopalz.lastHere")
        try mainLog.save(GutLog(entries: (0..<2).map { GutLogEntry(type: .goodOl, at: Date(timeIntervalSince1970: Double($0) * 3600)) }))
        let model = model(fake)
        try await signsIn("ari", model, fake)
        await model.logSaved()
        #expect(model.log.count == 2)
        return model
    }

    @Test func aSaveEndsInItsOwnFileAfterSomeoneElseSignsIn() async throws {
        let fake = service(for: "ari")
        let model = try await ariIsHere(fake)
        logFiles.shut()
        model.logPrivately(.pizza)
        await model.signOut()
        try await signsIn("guest", model, fake)
        #expect(model.isSaving)
        #expect(model.log.count == 0)
        model.logPrivately(.coffee)
        await model.signOut()
        try await signsIn("ari", model, fake)
        #expect(model.log.count == 3)
        #expect(model.log.entries.last?.type == .pizza)
        model.logPrivately(.stanky)
        logFiles.open()
        await model.logSaved()
        #expect(try savedLog(of: "ari").count == 4)
        await model.signOut()
        try await signsIn("guest", model, fake)
        #expect(model.log.entries.map(\.type) == [.coffee])
        await model.logSaved()
        #expect(try savedLog(of: "guest").entries.map(\.type) == [.coffee])
    }

    @Test func oneLoggedJustBeforeTheFirstSignInIsYours() async throws {
        // The main file is someone else's, so this one waits in the loose one.
        defaults.set("guest", forKey: "poopalz.logOwner")
        defaults.set("", forKey: "poopalz.lastHere")
        let fake = service(for: "ari")
        let model = model(fake)
        let entry = model.logPrivately(.coffee)
        try await signsIn("ari", model, fake)
        #expect(model.log.entries.map(\.id) == [entry.id])
        await until { !mainLog.loose.exists && mainLog.shelf(for: "ari").exists }
        #expect(!mainLog.loose.exists)
        #expect(try savedLog(of: "ari").entries.map(\.id) == [entry.id])
        await model.signOut()
        try await signsIn("guest", model, fake)
        #expect(model.log.count == 0)
    }

    @Test func whatYouLogWhileYourBackupComesBackIsKept() async throws {
        let (fake, keys) = (service(for: "ari"), MemoryLogKeyStore())
        func phone(_ name: String) throws -> (AppModel, GutLogFile) {
            let file = GutLogFile(url: dir.appendingPathComponent("\(name)/log.json"))
            return (AppModel(api: fake, tokens: MemoryTokenStore(), logFile: file, defaults: try #require(UserDefaults(suiteName: "poopalz.tests.\(UUID().uuidString)")), logKeys: keys, beforeLogFile: logFiles.pass), file)
        }
        let (old, _) = try phone("old")
        try await signsIn("ari", old, fake)
        old.logPrivately(.goodOl)
        await old.syncLog()
        #expect(await fake.lockedLog(of: "ari") != nil)

        // The new phone's own log can't be read until later, so what's logged first is in memory only.
        let own = GutLogFile(url: dir.appendingPathComponent("new/log.json"))
        try own.save(GutLog(entries: [GutLogEntry(type: .stanky, at: Date(timeIntervalSince1970: 1_000_000))]))
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: own.url.path)
        let (new, file) = try phone("new")
        #expect(new.log.count == 0)
        await fake.holdBackups(true)
        try await signsIn("ari", new, fake)
        let syncing = Task { await new.syncLog() }
        try await wait { await fake.heldBackupCount > 0 }
        new.logPrivately(.coffee)
        await new.logSaved()
        #expect(new.logUnsaved)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: own.url.path)
        logFiles.shut()
        await fake.holdBackups(false)
        await until { new.log.entries.contains { $0.type == .goodOl } }
        #expect(new.isSaving)
        new.logPrivately(.pizza)
        logFiles.open()
        await syncing.value
        await new.logSaved()
        #expect(new.log.count == 4)
        #expect(Set(new.log.entries.map(\.type)) == [.stanky, .goodOl, .coffee, .pizza])
        #expect(try file.load() == new.log)
    }

    @Test func anAccountDeletedDuringASaveLeavesNothing() async throws {
        let fake = service(for: "ari")
        let model = try await ariIsHere(fake)
        logFiles.shut()
        model.logPrivately(.pizza)
        #expect(model.isSaving)
        #expect(model.savingTime != nil, "iOS could put the app to sleep halfway")
        let deleting = Task { try await model.deleteAccount() }
        await until { model.account == nil }
        #expect(model.isSaving && model.log.count == 0)
        logFiles.open()
        try await deleting.value
        await until { !model.isSaving }
        #expect(!model.isSaving && model.savingTime == nil)
        #expect(model.log.count == 0)
        #expect(!keepsLog(of: "ari"), "The save brought it back")
        #expect(self.model(fake).log.count == 0)
    }

    @Test func signingInWhileALogIsBeingDeletedLosesNothing() async throws {
        let fake = service(for: "ari")
        let model = try await ariIsHere(fake)
        logFiles.shut()
        let deleting = Task { try await model.deleteAccount() }
        await until { model.account == nil }
        try await signsIn("guest", model, fake)
        model.logPrivately(.coffee)
        #expect(mainLog.exists && model.log.entries.map(\.type) == [.coffee])
        logFiles.open()
        try await deleting.value
        await model.logSaved()
        #expect(!keepsLog(of: "ari"))
        #expect(model.log.entries.map(\.type) == [.coffee])
        #expect(try savedLog(of: "guest").entries.map(\.type) == [.coffee])
    }

    /// Ari's account is slow to go. Ari signs out, and a guest comes and goes before it has.
    @Test func aSlowDeletionLeavesTheNextPersonsLogAlone() async throws {
        let fake = service(for: "ari")
        let model = try await ariLogsOne(fake)
        await fake.holdDeletion()
        let deleting = Task { try await model.deleteAccount() }
        try await wait { await fake.isDeleting }
        await model.signOut()
        try await signsIn("guest", model, fake)
        model.logPrivately(.pizza)
        await model.logSaved()
        await model.signOut()
        await fake.letDeletionGo()
        try await deleting.value
        #expect(!keepsLog(of: "ari"))
        #expect(try savedLog(of: "guest").entries.map(\.type) == [.pizza])
        try await signsIn("guest", model, fake)
        #expect(model.log.entries.map(\.type) == [.pizza])
    }

    @Test func aLogThatCannotBeDeletedIsNeverSeenAgain() async throws {
        let fake = service(for: "ari")
        let model = try await ariLogsOne(fake)
        try await whileNothingCanBeSaved {
            try await model.deleteAccount()
            #expect(model.log.count == 0)
            #expect(defaults.string(forKey: "poopalz.logOwner") == "ari", "The next person would get it")
            #expect(self.model(fake).log.count == 0)
            try await signsIn("guest", model, fake)
            #expect(model.log.count == 0)
            model.logPrivately(.coffee)
        }
        await model.syncLog()
        #expect(!keepsLog(of: "ari"))
        #expect(model.log.entries.map(\.type) == [.coffee])
        #expect(try savedLog(of: "guest").entries.map(\.type) == [.coffee])
    }

    /// The app closed halfway through moving what was logged before Ari signed in.
    @Test func whatWasOnItsWayToYoursNeverGoesToTheNextPerson() async throws {
        defaults.set("someone", forKey: "poopalz.logOwner")
        defaults.set("", forKey: "poopalz.lastHere")
        defaults.set("ari", forKey: "poopalz.looseOwner")
        try mainLog.loose.save(GutLog(entries: [GutLogEntry(type: .coffee, at: Date(timeIntervalSince1970: 1_000_000))]))
        let fake = service(for: "ari")
        let model = model(fake)
        #expect(model.log.count == 0)
        try await signsIn("guest", model, fake)
        #expect(model.log.count == 0)
        await model.syncLog()
        await model.signOut()
        try await signsIn("ari", model, fake)
        #expect(model.log.entries.map(\.type) == [.coffee])
        await until { !mainLog.loose.exists && defaults.object(forKey: "poopalz.looseOwner") == nil }
        #expect(!mainLog.loose.exists)
        #expect(defaults.object(forKey: "poopalz.looseOwner") == nil)
        #expect(try savedLog(of: "ari").entries.map(\.type) == [.coffee])
    }

    @Test(arguments: [false, true]) func aFullPhoneAtYourFirstSignInKeepsWhatYouLogged(reopened: Bool) async throws {
        defaults.set("someone", forKey: "poopalz.logOwner")
        defaults.set("", forKey: "poopalz.lastHere")
        let fake = service(for: "ari")
        var model = model(fake)
        model.logPrivately(.coffee)
        await model.logSaved()
        #expect(mainLog.loose.exists)
        try await whileNothingCanBeSaved {
            try await signsIn("ari", model, fake)
            #expect(model.log.entries.map(\.type) == [.coffee])
            await model.logSaved()
            #expect(model.logUnsaved)
            if reopened {
                model = self.model(fake)
                #expect(model.log.entries.map(\.type) == [.coffee], "It isn't there until something else fetches")
            }
            await model.signOut()
            try await signsIn("guest", model, fake)
            #expect(model.log.count == 0)
        }
        await model.syncLog()
        #expect(model.log.count == 0)
        await model.signOut()
        try await signsIn("ari", model, fake)
        await model.syncLog()
        #expect(model.log.entries.map(\.type) == [.coffee])
        #expect(try savedLog(of: "ari").entries.map(\.type) == [.coffee])
        await until { !mainLog.loose.exists }
        #expect(!mainLog.loose.exists)
    }

    /// Ari's log has what was logged before the sign-in, but the file that came from can't be deleted.
    private func ariLeavesALooseFile(_ fake: FakePoopalzService) async throws -> AppModel {
        defaults.set("someone", forKey: "poopalz.logOwner")
        defaults.set("", forKey: "poopalz.lastHere")
        try mainLog.loose.save(GutLog(entries: [GutLogEntry(type: .coffee, at: Date(timeIntervalSince1970: 1_000_000))]))
        try keepsLoose(true)
        let model = try await signIn(as: "ari", on: fake)
        await model.syncLog()
        #expect(try savedLog(of: "ari").entries.map(\.type) == [.coffee])
        #expect(mainLog.loose.exists)
        #expect(defaults.string(forKey: "poopalz.looseOwner") == "ari")
        return model
    }

    private func keepsLoose(_ on: Bool) throws { try FileManager.default.setAttributes([.immutable: on], ofItemAtPath: mainLog.loose.url.path) }

    @Test func whatYouDeleteNeverComesBackFromALeftoverFile() async throws {
        let fake = service(for: "ari")
        let model = try await ariLeavesALooseFile(fake)
        model.deletePoo(model.log.entries[0].id)
        await model.logSaved()
        let again = self.model(fake)
        #expect(again.log.count == 0)
        try keepsLoose(false)
        await again.syncLog()
        await until { !mainLog.loose.exists }
        #expect(!mainLog.loose.exists && again.log.count == 0)
        #expect(try savedLog(of: "ari").count == 0)
    }

    /// An older build put Ari's coffee in Ari's log, couldn't delete the loose file it came from, and didn't say whose it was.
    private func anOlderBuildLeftAris(_ coffee: GutLogEntry, alsoHad: Bool = true, onAShelf: Bool = false, deleted: Bool = false) throws {
        defaults.set(onAShelf ? "someone" : "ari", forKey: "poopalz.logOwner")
        defaults.set("", forKey: "poopalz.lastHere")
        var log = GutLog(entries: alsoHad ? [coffee] : [])
        if deleted { log.remove(coffee.id, now: coffee.at.addingTimeInterval(60)) }
        try (onAShelf ? mainLog.shelf(for: "ari") : mainLog).save(log)
        try mainLog.loose.save(GutLog(entries: [coffee]))
    }

    private let oldCoffee = GutLogEntry(type: .coffee, at: Date(timeIntervalSince1970: 1_000_000))

    @Test(arguments: [false, true], [false, true]) func aLeftoverFileFromAnOlderBuildNeverGoesToTheNextPerson(onAShelf: Bool, deleted: Bool) async throws {
        try anOlderBuildLeftAris(oldCoffee, onAShelf: onAShelf, deleted: deleted)
        let fake = service(for: "guest")
        let model = try await signIn(as: "guest", on: fake)
        #expect(model.log.count == 0)
        await model.syncLog()
        await model.logSaved()
        #expect(try savedLog(of: "guest").count == 0)
        try await model.deleteAccount()
        try await signsIn("ari", model, fake)
        #expect(model.log.count == (deleted ? 0 : 1))
        await until { !mainLog.loose.exists }
        #expect(!mainLog.loose.exists)
        #expect(try savedLog(of: "ari").count == (deleted ? 0 : 1))
    }

    @Test func aLooseFileNobodyHasHadGoesToTheFirstToSignIn() async throws {
        try anOlderBuildLeftAris(oldCoffee, alsoHad: false)
        let fake = service(for: "guest")
        let model = try await signIn(as: "guest", on: fake)
        #expect(model.log.entries.map(\.id) == [oldCoffee.id])
        await until { !mainLog.loose.exists }
        #expect(!mainLog.loose.exists)
        #expect(try savedLog(of: "guest").entries.map(\.id) == [oldCoffee.id])
    }

    /// While Ari's log can't be read, nobody can tell whether the loose file is Ari's.
    @Test(arguments: [false, true]) func aLooseFileWaitsUntilItsKnownWhoseItIs(aris: Bool) async throws {
        try anOlderBuildLeftAris(oldCoffee, alsoHad: aris, onAShelf: true)
        let shelf = mainLog.shelf(for: "ari").url.path
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: shelf)
        let fake = service(for: "guest")
        let first = try await signIn(as: "guest", on: fake)
        await first.syncLog()
        #expect(mainLog.loose.exists)
        #expect(try savedLog(of: "guest").count == 0)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: shelf)
        let again = model(fake)
        #expect(again.log.entries.map(\.id) == (aris ? [] : [oldCoffee.id]))
    }

    /// The app opened before the phone's first unlock, and the guest signs in after it.
    @Test(arguments: Coffee.allCases, [false, true]) func aLooseFileThatCanBeReadLaterIsStillChecked(ari: Coffee, accountGoes: Bool) async throws {
        try anOlderBuildLeftAris(oldCoffee, alsoHad: ari != .neverHad, onAShelf: true, deleted: ari == .deleted)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: mainLog.loose.url.path)
        let fake = service(for: "guest")
        let model = model(fake)
        #expect(model.log.count == 0)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: mainLog.loose.url.path)
        if accountGoes {
            await fake.deleteElsewhere("ari")
            await model.forgetDeletedAccounts()
            #expect(!mainLog.shelf(for: "ari").exists)
        }
        try await signsIn("guest", model, fake)
        await model.syncLog()
        await model.logSaved()
        #expect(model.log.entries.map(\.id) == (ari == .neverHad ? [oldCoffee.id] : []))
        #expect(try savedLog(of: "guest").entries.map(\.id) == (ari == .neverHad ? [oldCoffee.id] : []))
        await until { !mainLog.loose.exists }
        #expect(!mainLog.loose.exists)
    }

    /// Ari's damaged log can't be replaced yet, so the leftover file has the only copy of the coffee.
    @Test func theLastCopyStaysUntilItsOwnerHasItBack() async throws {
        try anOlderBuildLeftAris(oldCoffee, onAShelf: true)
        try mainLog.loose.save(GutLog(entries: [oldCoffee, laterBeer]))
        try damageAris()
        let shelf = mainLog.shelf(for: "ari").url.path
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: shelf)
        defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: shelf) }
        let fake = service(for: "guest")
        let model = try await signIn(as: "guest", on: fake)
        await model.syncLog()
        await until { !model.isSaving }
        #expect(model.log.entries.allSatisfy { $0.type == .beer })
        #expect(try mainLog.loose.load().entries.contains { $0.id == oldCoffee.id }, "Nothing on the phone has the coffee now")
        try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: shelf)
        // Next time, Ari's log can't even be read.
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: shelf)
        let locked = self.model(fake)
        await locked.syncLog()
        await until { !locked.isSaving }
        #expect(try mainLog.loose.load().entries.contains { $0.id == oldCoffee.id }, "Nothing on the phone has the coffee now")
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: shelf)
        let again = self.model(fake)
        await until { !mainLog.loose.exists }
        #expect(!mainLog.loose.exists)
        #expect(again.log.entries.map(\.type) == [.beer])
        #expect(try savedLog(of: "guest").entries.map(\.type) == [.beer])
        #expect(try savedLog(of: "ari").entries.map(\.type) == [.coffee])
    }

    /// The same, but it's Ari who signs in.
    @Test func theLastCopyStaysWhileItsOwnerIsHere() async throws {
        try anOlderBuildLeftAris(oldCoffee, onAShelf: true)
        try mainLog.loose.save(GutLog(entries: [oldCoffee, laterBeer]))
        try damageAris()
        let shelf = mainLog.shelf(for: "ari").url.path
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: shelf)
        defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: shelf) }
        let model = try await signIn(as: "ari", on: service(for: "ari"))
        await model.syncLog()
        await until { !model.isSaving }
        #expect(try mainLog.loose.load().entries.contains { $0.id == oldCoffee.id }, "Nothing on the phone has the coffee now")
        try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: shelf)
        await model.syncLog()
        await until { !mainLog.loose.exists }
        #expect(!mainLog.loose.exists)
        #expect(Set(try savedLog(of: "ari").entries.map(\.id)) == [oldCoffee.id, laterBeer.id])
    }

    /// Nobody is signed in, and Ari's log or the loose one can't be read at first.
    @Test(arguments: [false, true], [false, true]) func aLooseLogIsOutOfSightUntilItsKnownWhoseItIs(looseIsShut: Bool, logsOne: Bool) async throws {
        try anOlderBuildLeftAris(oldCoffee, onAShelf: true)
        try mainLog.loose.save(GutLog(entries: [oldCoffee, laterBeer]))
        let shut = (looseIsShut ? mainLog.loose : mainLog.shelf(for: "ari")).url.path
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: shut)
        let model = model(service(for: "guest"))
        #expect(model.log.count == 0)
        if logsOne {
            model.logPrivately(.pizza)
            await model.logSaved()
            #expect(!model.log.entries.contains { $0.type == .coffee || $0.type == .beer })
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: shut)
        await model.syncLog()
        #expect(Set(model.log.entries.map(\.type)) == (logsOne ? [.beer, .pizza] : [.beer]))
    }

    /// The loose log is unlocked while something new is being saved in it, and the sync that follows is already waiting for that.
    @Test func aLooseLogShowsAsSoonAsItsSaveSaysWhatIsInIt() async throws {
        try anOlderBuildLeftAris(oldCoffee, onAShelf: true)
        try mainLog.loose.save(GutLog(entries: [oldCoffee, laterBeer]))
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: mainLog.loose.url.path)
        let model = model(service(for: "guest"))
        logFiles.shut()
        model.logPrivately(.pizza)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: mainLog.loose.url.path)
        // The sync comes three seconds after a change, and nothing else would look again.
        try await Task.sleep(for: .seconds(4))
        #expect(model.log.count == 0)
        logFiles.open()
        await until { model.log.count == 2 }
        #expect(Set(model.log.entries.map(\.type)) == [.beer, .pizza])
    }

    /// The folder can't be listed, so nobody can tell who has a log in it.
    @Test(arguments: Coffee.allCases) func aFolderThatCantBeListedNeverMeansNobodyHadIt(ari: Coffee) async throws {
        try anOlderBuildLeftAris(oldCoffee, alsoHad: ari != .neverHad, onAShelf: true, deleted: ari == .deleted)
        let folder = mainLog.url.deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o300], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder) }
        let model = try await signIn(as: "guest", on: service(for: "guest"))
        await model.syncLog()
        #expect(model.log.count == 0 && mainLog.loose.exists)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        await model.syncLog()
        await until { !mainLog.loose.exists }
        #expect(!mainLog.loose.exists)
        #expect(try savedLog(of: "guest").entries.map(\.id) == (ari == .neverHad ? [oldCoffee.id] : []))
    }

    /// Ari signs in while their own damaged log can't be read.
    @Test(arguments: Coffee.allCases) func whatYouDeletedStaysDeletedWhenYouAreFirstToSignIn(ari: Coffee) async throws {
        try anOlderBuildLeftAris(oldCoffee, alsoHad: ari != .neverHad, onAShelf: true, deleted: ari == .deleted)
        try damageAris()
        let shelf = mainLog.shelf(for: "ari").url.path
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: shelf)
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        await model.syncLog()
        #expect(model.log.count == 0)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: shelf)
        await model.syncLog()
        await until { !mainLog.loose.exists }
        #expect(!mainLog.loose.exists)
        await model.logSaved()
        #expect(model.log.entries.map(\.id) == (ari == .deleted ? [] : [oldCoffee.id]))
        #expect(self.model(fake).log.entries.map(\.id) == (ari == .deleted ? [] : [oldCoffee.id]))
    }

    /// Ari's account has gone, but not the loose file it left. The next to sign in gets only what was logged since.
    @Test(arguments: [false, true]) func whatNobodyLoggedDuringADeleteGoesToTheNextToSignIn(deletesAgain: Bool) async throws {
        let fake = service(for: "ari")
        let model = try await ariLeavesALooseFile(fake)
        defer { try? keepsLoose(false) }
        try await model.deleteAccount()
        model.logPrivately(.beer)
        try await signsIn("guest", model, fake)
        await model.syncLog()
        #expect(!model.log.entries.contains { $0.type == .coffee })
        #expect(try savedLog(of: "guest").entries.map(\.type) == [.beer], "It would go if the app closed before the old file has")
        if deletesAgain { await model.forgetDeletedAccounts() }
        try keepsLoose(false)
        await model.syncLog()
        await until { model.log.count == 1 && !mainLog.loose.exists }
        #expect(!mainLog.loose.exists)
        #expect(try savedLog(of: "guest").entries.map(\.type) == [.beer])
    }

    /// The guest's account goes too, before Ari's file has. What's logged after that is Bo's.
    @Test func whatIsLoggedAfterASecondAccountGoesIsTheNextPersons() async throws {
        let fake = service(for: "ari")
        let model = try await ariLeavesALooseFile(fake)
        defer { try? keepsLoose(false) }
        try await model.deleteAccount()
        model.logPrivately(.beer)
        try await signsIn("guest", model, fake)
        try await model.deleteAccount()
        model.logPrivately(.pizza)
        try await signsIn("bo", model, fake)
        try keepsLoose(false)
        await model.syncLog()
        await until { model.log.count == 1 && !mainLog.loose.exists }
        #expect(model.log.entries.map(\.type) == [.pizza])
        #expect(!mainLog.loose.exists && !mainLog.shelf(for: "guest").exists)
        #expect(try savedLog(of: "bo").entries.map(\.type) == [.pizza])
    }

    /// The same, but the loose file is an older build's, which didn't say it was Ari's.
    @Test(arguments: [false, true]) func whatIsLoggedAfterAnAccountGoesIsNeverStillIts(duringItsSave: Bool) async throws {
        try anOlderBuildLeftAris(oldCoffee, onAShelf: true)
        try keepsLoose(true)
        defer { try? keepsLoose(false) }
        let fake = service(for: "guest")
        let model = self.model(fake)
        model.logPrivately(.beer)
        await until { !model.isSaving }
        #expect(model.log.entries.map(\.type) == [.beer])
        if duringItsSave { logFiles.shut() }
        try await signsIn("guest", model, fake)
        if !duringItsSave {
            await model.syncLog()
            #expect(try savedLog(of: "guest").entries.map(\.type) == [.beer])
        }
        let deleting = Task { try await model.deleteAccount() }
        await until { model.account == nil }
        model.logPrivately(.pizza)
        #expect(model.log.entries.map(\.type) == [.pizza])
        try await signsIn("bo", model, fake)
        try keepsLoose(false)
        logFiles.open()
        try await deleting.value
        await model.syncLog()
        await until { model.log.count == 1 && !mainLog.loose.exists && !mainLog.shelf(for: "guest").exists }
        #expect(model.log.entries.map(\.type) == [.pizza])
        #expect(!mainLog.loose.exists && !mainLog.shelf(for: "guest").exists)
        #expect(try savedLog(of: "bo").entries.map(\.type) == [.pizza])
        #expect(try savedLog(of: "ari").entries.map(\.id) == [oldCoffee.id])
    }

    /// Ari has two files and only the shelf can be read when Ari's account goes, so it's all that ever says what was Ari's.
    @Test(arguments: Coffee.allCases) func whatOneOfYourFilesSaysOutlivesIt(ari: Coffee) async throws {
        try anOlderBuildLeftAris(oldCoffee, alsoHad: ari != .neverHad, onAShelf: true, deleted: ari == .deleted)
        defaults.set("ari", forKey: "poopalz.logOwner")
        try mainLog.save(GutLog(entries: [laterBeer]))
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: mainLog.url.path)
        let fake = service(for: "guest")
        let model = try await signIn(as: "guest", on: fake)
        await fake.deleteElsewhere("ari")
        await model.forgetDeletedAccounts()
        #expect(!mainLog.shelf(for: "ari").exists)
        #expect(model.log.count == 0 && mainLog.loose.exists)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: mainLog.url.path)
        await model.syncLog()
        await until { !mainLog.loose.exists }
        #expect(!mainLog.loose.exists)
        #expect(model.log.entries.map(\.id) == (ari == .neverHad ? [oldCoffee.id] : []))
        #expect(try savedLog(of: "guest").entries.map(\.id) == (ari == .neverHad ? [oldCoffee.id] : []))
    }

    /// The file can't be changed, and what's in it turns out to be Ari's first and Bo's later.
    @Test func whatIsKnownToBeSomeonesStaysKnown() async throws {
        try anOlderBuildLeftAris(oldCoffee, onAShelf: true)
        try mainLog.loose.save(GutLog(entries: [oldCoffee, laterBeer]))
        try mainLog.shelf(for: "bo").save(GutLog(entries: [laterBeer]))
        let bos = mainLog.shelf(for: "bo").url.path
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: bos)
        try keepsLoose(true)
        defer { try? keepsLoose(false) }
        let fake = service(for: "ari")
        let model = model(fake)
        await until { !model.isSaving }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: bos)
        try await signsIn("ari", model, fake)
        await model.syncLog()
        #expect(model.log.entries.map(\.type) == [.coffee])
        try await model.deleteAccount()
        #expect(mainLog.loose.exists && !mainLog.shelf(for: "ari").exists)
        defaults.removeObject(forKey: "poopalz.looseOwner")
        let again = self.model(fake)
        try await signsIn("guest", again, fake)
        await again.syncLog()
        await again.logSaved()
        #expect(again.log.count == 0)
        #expect(try savedLog(of: "guest").count == 0)
    }

    /// What Ari's log says of the coffee in the leftover file.
    enum Coffee: CaseIterable { case neverHad, has, deleted }

    private let laterBeer = GutLogEntry(type: .beer, at: Date(timeIntervalSince1970: 1_000_100))

    /// Ari had the coffee. Nobody has had the beer, whether it was in the file already or logged before anyone signed in.
    @Test(arguments: [false, true], [false, true]) func eachEntryOfALooseFileGoesToWhoeverHadIt(loggedNow: Bool, deleted: Bool) async throws {
        try anOlderBuildLeftAris(oldCoffee, onAShelf: true, deleted: deleted)
        if !loggedNow { try mainLog.loose.save(GutLog(entries: [oldCoffee, laterBeer])) }
        let fake = service(for: "guest")
        let model = model(fake)
        if loggedNow { model.logPrivately(.beer) }
        #expect(model.log.entries.map(\.type) == [.beer])
        try await signsIn("guest", model, fake)
        await model.syncLog()
        await until { !mainLog.loose.exists }
        #expect(try savedLog(of: "guest").entries.map(\.type) == [.beer])
        await model.signOut()
        try await signsIn("ari", model, fake)
        await model.logSaved()
        #expect(try savedLog(of: "ari").entries.map(\.type) == (deleted ? [] : [.coffee]))
        #expect(!mainLog.loose.exists)
    }

    /// Ari's log can't be read when an account on the phone goes: the guest's, or Ari's on another phone.
    @Test(arguments: [false, true]) func aDeletedAccountNeverSettlesWhoseALooseFileIs(aris: Bool) async throws {
        try anOlderBuildLeftAris(oldCoffee, onAShelf: true)
        let shelf = mainLog.shelf(for: "ari").url.path
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: shelf)
        let fake = service(for: "guest")
        let model = try await signIn(as: "guest", on: fake)
        if aris {
            await fake.deleteElsewhere("ari")
            await model.forgetDeletedAccounts()
        } else {
            try await model.deleteAccount()
        }
        #expect(mainLog.loose.exists && mainLog.shelf(for: "ari").exists)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: shelf)
        if aris {
            await model.forgetDeletedAccounts()
            await model.syncLog()
            await model.logSaved()
            #expect(model.log.count == 0)
            #expect(try savedLog(of: "guest").count == 0)
            #expect(!mainLog.shelf(for: "ari").exists)
        } else {
            try await signsIn("ari", model, fake)
            await model.logSaved()
            #expect(model.log.entries.map(\.id) == [oldCoffee.id])
        }
        await until { !mainLog.loose.exists }
        #expect(!mainLog.loose.exists)
    }

    /// The loose file can't be deleted, and by the next time the app opens, the log that showed whose it was is gone.
    @Test func aLeftoverFileOutlivingItsAccountIsStillNobodyElses() async throws {
        try anOlderBuildLeftAris(oldCoffee, onAShelf: true)
        try keepsLoose(true)
        defer { try? keepsLoose(false) }
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        try await model.deleteAccount()
        #expect(mainLog.loose.exists && !mainLog.shelf(for: "ari").exists)
        defaults.removeObject(forKey: "poopalz.looseOwner")
        await fake.setAccount(Account(id: "guest", name: "guest", handle: "guest", inviteCode: "codeguest", signIns: ["apple"]))
        let guest = try await signIn(as: "guest", on: fake)
        await guest.syncLog()
        await guest.logSaved()
        #expect(guest.log.count == 0)
        #expect(try savedLog(of: "guest").count == 0)
    }

    private func damageAris(_ file: GutLogFile? = nil) throws {
        let file = file ?? mainLog.shelf(for: "ari")
        try (Data(contentsOf: file.url).dropLast() + Data("oops".utf8)).write(to: file.url)
        #expect(throws: (any Error).self) { try file.load() }
    }

    /// Older builds could leave Ari two files. Both are damaged, and only one says whether the coffee was deleted.
    @Test(arguments: [false, true]) func aDeletionInOneOfYourFilesHoldsForBoth(deleted: Bool) async throws {
        try anOlderBuildLeftAris(oldCoffee, alsoHad: deleted, deleted: deleted)
        try mainLog.shelf(for: "ari").save(GutLog(entries: [oldCoffee]))
        try damageAris(mainLog)
        try damageAris()
        let fake = service(for: "guest")
        let model = try await signIn(as: "guest", on: fake)
        await model.syncLog()
        await until { !mainLog.loose.exists }
        #expect(!mainLog.loose.exists && model.log.count == 0)
        await model.signOut()
        try await signsIn("ari", model, fake)
        await model.syncLog()
        #expect(model.log.entries.map(\.id) == (deleted ? [] : [oldCoffee.id]))
        #expect(try savedLog(of: "ari").entries.map(\.id) == (deleted ? [] : [oldCoffee.id]))
    }

    /// A damaged log still holds the ids of what was in it, so its owner gets back what they hadn't deleted, and nobody else does.
    /// It may have been moved aside, with nothing in its place.
    @Test(arguments: Coffee.allCases, [false, true]) func aDamagedLogStillSaysWhatWasInIt(ari: Coffee, movedAside: Bool) async throws {
        try anOlderBuildLeftAris(oldCoffee, alsoHad: ari != .neverHad, onAShelf: true, deleted: ari == .deleted)
        try damageAris()
        let shelf = mainLog.shelf(for: "ari").url
        if movedAside { try FileManager.default.moveItem(at: shelf, to: shelf.appendingPathExtension("damaged-\(UUID().uuidString)")) }
        let fake = service(for: "guest")
        let model = try await signIn(as: "guest", on: fake)
        await model.syncLog()
        await until { !mainLog.loose.exists }
        #expect(!mainLog.loose.exists)
        #expect(model.log.entries.map(\.id) == (ari == .neverHad ? [oldCoffee.id] : []))
        await model.signOut()
        try await signsIn("ari", model, fake)
        #expect(model.log.entries.map(\.id) == (ari == .has ? [oldCoffee.id] : []))
    }

    @Test(arguments: [false, true]) func aLeftoverFileGoesWithItsAccount(deletedElsewhere: Bool) async throws {
        let fake = service(for: "ari")
        let model = try await ariLeavesALooseFile(fake)
        if deletedElsewhere {
            await model.signOut()
            try await signsIn("guest", model, fake)
            await fake.deleteElsewhere("ari")
            try mainLog.shelf(for: "ari").delete()
            defaults.removeObject(forKey: "poopalz.backup.ari")
        } else {
            try await model.deleteAccount()
            #expect(model.log.count == 0)
            #expect(mainLog.loose.exists && !mainLog.shelf(for: "ari").exists)
        }
        try keepsLoose(false)
        let again = self.model(fake)
        #expect(again.log.count == 0)
        await again.forgetDeletedAccounts()
        #expect(!mainLog.loose.exists)
        #expect(defaults.object(forKey: "poopalz.looseOwner") == nil)
        #expect(again.log.count == 0)
    }

    @Test func signingInClaimsNoLooseLogWhenThereIsNone() async throws {
        defaults.set("someone", forKey: "poopalz.logOwner")
        defaults.set("", forKey: "poopalz.lastHere")
        let fake = service(for: "guest")
        let model = try await signIn(as: "guest", on: fake)
        #expect(defaults.object(forKey: "poopalz.looseOwner") == nil)
        await model.signOut()
        try await signsIn("kid", model, fake)
        try await model.deleteAccount()
        model.logPrivately(.coffee)
        #expect(model.log.entries.map(\.type) == [.coffee])
        await model.logSaved()
        #expect(self.model(fake).log.entries.map(\.type) == [.coffee])
    }

    /// The network came back while the log was still being saved.
    @Test func oneSentDuringItsSaveIsNotSaidToBeWaiting() async throws {
        let fake = service(for: "ari")
        let model = try await ariIsHere(fake)
        let result = try await drop(.pizza, model, fake) {}
        #expect(result.outcome != .queued && result.dropID != nil)
        let loo = model.celebration(of: .pizza, result, to: .all, dropID: result.dropID)
        #expect(loo.sent && loo.message != AppModel.queuedWords)
    }

    /// Logs one offline, and has `then` happen once it's waiting and while its save is still going.
    private func drop(_ type: PooType, _ model: AppModel, _ fake: FakePoopalzService, then: () async -> Void) async throws -> (entry: UUID, outcome: AppModel.DropOutcome, dropID: String?) {
        await model.logSaved()
        await fake.setOffline(true)
        logFiles.shut()
        let dropping = Task { await model.drop(type, to: .all) }
        await until { model.outbox.items.contains { $0.type == type && $0.attempts > 0 } }
        #expect(model.outbox.items.contains { $0.type == type && $0.attempts > 0 })
        await fake.setOffline(false)
        await then()
        await model.flushOutbox(force: true)
        #expect(model.outbox.isEmpty && model.isSaving)
        logFiles.open()
        return await dropping.value
    }

    /// The loo the 🚨 was sent from had asked to hear about the same poo.
    @Test(arguments: [false, true], [false, true]) func whatAWarningBecameIsNotLeftWaiting(duringTheSave: Bool, looStillOpen: Bool) async throws {
        let fake = service(for: "ari")
        let model = try await ariIsHere(fake)
        await fake.setOffline(true)
        let warned = await model.drop(.warning, to: .all)
        var first: WheelScreen.Celebration? = model.celebration(of: .warning, warned, to: .all, dropID: nil)
        #expect(first?.message == AppModel.queuedWords)
        if !looStillOpen { first = nil }
        let result: (entry: UUID, outcome: AppModel.DropOutcome, dropID: String?)
        if duringTheSave {
            result = try await drop(.goodOl, model, fake) {}
            #expect(result.outcome != .queued)
        } else {
            result = await model.drop(.goodOl, to: .all)
            #expect(result.outcome == .queued)
            await fake.setOffline(false)
            await model.flushOutbox(force: true)
        }
        #expect(result.entry == warned.entry)
        let loo = model.celebration(of: .goodOl, result, to: .all, dropID: nil)
        await until { (loo.room.landed ?? loo.message) != AppModel.queuedWords }
        #expect((loo.room.landed ?? loo.message) != AppModel.queuedWords)
        if let first {
            await until { first.room.landed != nil }
            #expect(first.room.landed != nil)
        }
    }

    @Test func oneRefusedDuringItsSaveHasNoLooOfItsOwn() async throws {
        let fake = service(for: "ari")
        let model = try await ariIsHere(fake)
        #expect(await model.drop(.warning, to: .all).dropID != nil)
        let result = try await drop(.goodOl, model, fake) {
            await fake.setFailNextDrops(1, with: .api(status: 400, code: "not_a_pal", message: "You can only drop on your pals."))
        }
        guard case .loggedOnly = result.outcome else { Issue.record("\(result.outcome)"); return }
        #expect(result.dropID == nil)
    }

    @Test func aLeftoverFileThatGoesWhileAGuestIsHereIsNobodysAnyMore() async throws {
        let fake = service(for: "ari")
        let model = try await ariLeavesALooseFile(fake)
        await model.signOut()
        try await signsIn("guest", model, fake)
        #expect(model.log.count == 0)
        try keepsLoose(false)
        await model.syncLog()
        await until { !mainLog.loose.exists && defaults.object(forKey: "poopalz.looseOwner") == nil }
        #expect(!mainLog.loose.exists)
        #expect(defaults.object(forKey: "poopalz.looseOwner") == nil, "What's logged with nobody signed in would never be seen")
        #expect(model.log.count == 0)
    }

    @Test func whatIsLoggedWhileALeftoverFileIsBeingDeletedIsNobodysElse() async throws {
        let fake = service(for: "ari")
        let model = try await ariLeavesALooseFile(fake)
        try keepsLoose(false)
        logFiles.shut()
        let deleting = Task { try await model.deleteAccount() }
        await until { model.account == nil }
        model.logPrivately(.pizza)
        #expect(mainLog.loose.exists)
        logFiles.open()
        try await deleting.value
        await model.logSaved()
        #expect(defaults.object(forKey: "poopalz.looseOwner") == nil)
        #expect(model.log.entries.map(\.type) == [.pizza])
        #expect(self.model(fake).log.entries.map(\.type) == [.pizza])
    }

    @Test func oneSentBeforeItsLooOpensIsNotLeftWaiting() async throws {
        let fake = service(for: "ari")
        let model = try await ariLogsOne(fake)
        await fake.setOffline(true)
        let result = await model.drop(.pizza, to: .all)
        #expect(result.outcome == .queued)
        await fake.setOffline(false)
        await model.flushOutbox(force: true)
        let loo = model.celebration(of: .pizza, result, to: .all, dropID: nil)
        await until { loo.room.landed != nil }
        #expect(try #require(loo.room.landed) != AppModel.queuedWords)
    }

    @Test func aWarningThatWentSaysNothingAboutHowItEnded() async throws {
        let fake = service(for: "ari")
        let model = try await ariLogsOne(fake)
        await fake.setOffline(true)
        #expect(await model.drop(.warning, to: .all).outcome == .queued)
        await fake.setOffline(false)
        await model.flushOutbox(force: true)
        #expect(model.outbox.isEmpty)
        await fake.setOffline(true)
        #expect(await model.drop(.goodOl, to: .all).outcome == .queued)
    }

    @Test func aShelfThatCannotBeReadYetComesBackWhenItCan() async throws {
        defaults.set("ari", forKey: "poopalz.logOwner")
        defaults.set("ari", forKey: "poopalz.lastHere")
        let shelf = mainLog.shelf(for: "ari")
        try shelf.save(GutLog(entries: [GutLogEntry(type: .pizza, at: Date(timeIntervalSince1970: 1_000_000))]))
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: shelf.url.path)
        let fake = service(for: "ari")
        let model = try await signIn(as: "ari", on: fake)
        await model.syncLog()
        #expect(model.log.count == 0 && shelf.exists)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: shelf.url.path)
        await model.syncLog()
        #expect(model.log.entries.map(\.type) == [.pizza])
        await until { !shelf.exists }
        #expect(!shelf.exists)
        #expect(try savedLog(of: "ari").entries.map(\.type) == [.pizza])
    }

    @Test(arguments: [false, true]) func whatYouLogAfterDeletingYourAccountIsThereNextTime(firstDeleteFails: Bool) async throws {
        let fake = service(for: "ari")
        let model = try await ariLogsOne(fake)
        if firstDeleteFails {
            try await whileNothingCanBeSaved { try await model.deleteAccount() }
        } else {
            try await model.deleteAccount()
        }
        model.logPrivately(.coffee)
        await model.syncLog()
        await fake.deleteElsewhere("ari")
        await model.forgetDeletedAccounts()
        #expect(model.log.entries.map(\.type) == [.coffee])
        let again = self.model(fake)
        #expect(again.log.entries.map(\.type) == [.coffee])
        #expect(!keepsLog(of: "ari"))
        try await signsIn("guest", again, fake)
        #expect(again.log.entries.map(\.type) == [.coffee])
    }

    @Test func startingOverWithNobodySignedInLeavesNothing() async throws {
        for file in [mainLog, mainLog.loose] { try file.save(GutLog(entries: [GutLogEntry(type: .pizza, at: .now)])) }
        let model = model()
        #expect(model.log.count == 1)
        await model.wipeLocal().value
        #expect(!mainLog.exists && !mainLog.loose.exists)
        #expect(self.model().log.count == 0)
    }

    @Test(arguments: [false, true]) func whatYouDeleteOnAFullPhoneStaysDeleted(all: Bool) async throws {
        let fake = service(for: "ari")
        let model = try await ariLogsOne(fake)
        try await whileNothingCanBeSaved {
            if all { model.deleteLog() } else { model.deletePoo(model.log.entries[0].id) }
            #expect(model.log.count == 0)
            await model.logSaved()
            #expect(model.logUnsaved && model.log.count == 0)
        }
        await model.syncLog()
        #expect(!model.logUnsaved && model.log.count == 0)
        #expect(try savedLog(of: "ari").count == 0)
        #expect(self.model(fake).log.count == 0)
    }

    /// What the loo says once yours is sent is about that save, whatever the last one did.
    @Test(arguments: [false, true]) func theLooSaysWhetherYoursWasSaved(roomInTheEnd: Bool) async throws {
        let fake = service(for: "ari")
        let model = try await ariLogsOne(fake)
        await fake.setOffline(true)
        func queue() async throws -> PlayRoom {
            let result = await model.drop(.pizza, to: .all)
            #expect(result.outcome == .queued)
            return model.celebration(of: .pizza, result, to: .all, dropID: nil).room
        }
        if roomInTheEnd {
            var room: PlayRoom?
            try await whileNothingCanBeSaved { room = try await queue() }
            await fake.setOffline(false)
            await model.flushOutbox(force: true)
            await until { room?.landed != nil }
            #expect(try #require(room?.landed) != AppModel.unsavedWords)
        } else {
            let room = try await queue()
            try await whileNothingCanBeSaved {
                await fake.setOffline(false)
                await model.flushOutbox(force: true)
                await until { room.landed != nil }
                #expect(room.landed == AppModel.unsavedWords)
            }
        }
    }

    /// A guard: a guest who deletes their account takes only their own log.
    @Test func aGuestDeletingTheirAccountLeavesYourLog() async throws {
        let fake = service(for: "ari")
        let model = try await ariLogsOne(fake)
        await model.signOut()
        try await signsIn("guest", model, fake)
        model.logPrivately(.coffee)
        try await model.deleteAccount()
        #expect(model.log.count == 0)
        #expect(!keepsLog(of: "guest"))
        #expect(self.model(fake).log.count == 0, "Nobody is here, so nobody's log is")
        try await signsIn("ari", model, fake)
        #expect(model.log.entries.map(\.type) == [.goodOl])
    }

    /// Signing in to an account you already had folds the one from before sign-in into it, unsent drops too.
    @Test func dropsFromBeforeSignInFollowYouIntoYourAccount() async throws {
        defaults.set(try JSONEncoder.poopalz.encode(Account(id: "old", name: "Ari", handle: "ari-7k2", inviteCode: "code1234")), forKey: "poopalz.account")
        try OutboxFile(url: dir.appendingPathComponent("outbox.json")).save(Outbox(items: [OutboxDrop(id: "c1", type: .coffee, audience: .all, at: Date())]))
        let fake = service(for: "ari")
        let ari = try await signIn(as: "ari", on: fake)
        #expect(await sendsItsDrop(ari, fake))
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
        // The one the drop started may still be going.
        await until { model.backup.status == .saved }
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

    @Test func deletingOnePooTakesItFromTheLogAndEveryFeed() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        let kept = await model.drop(.goodOl, to: .all)
        let oops = await model.drop(.stanky, to: .all)
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { $0.fill(CGRect(x: 0, y: 0, width: 8, height: 8)) }
        try await model.keepPicture(picture, for: oops.entry)
        let inFeed = { @MainActor in Set(model.feed.map(\.id)).intersection([kept.dropID, oops.dropID].compactMap(\.self)) }
        await model.refreshFeed()
        #expect(inFeed().count == 2)

        // Offline, it's gone here at once, and the server hears after a relaunch.
        await fake.setOffline(true)
        model.deletePoo(oops.entry)
        #expect(model.log.entries.map(\.id) == [kept.entry])
        #expect(!model.privatePictures.has(oops.entry))
        #expect(inFeed() == [kept.dropID])
        await model.flushOutbox(force: true)
        await fake.setOffline(false)
        await model.refreshFeed()
        #expect(inFeed() == [kept.dropID], "a feed from before the server heard doesn't bring it back")
        #expect(try await fake.feed(before: nil, limit: 50).items.contains { $0.id == oops.dropID })
        await model.logSaved()
        let again = self.model(fake)
        await again.flushOutbox(force: true)
        #expect(try await !fake.feed(before: nil, limit: 50).items.contains { $0.id == oops.dropID })
        #expect(again.log.count == 1)
        #expect(again.streak == 1)
    }

    @Test func onePickedInTheFeedGoesFromTheLogToo() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        let logged = await model.drop(.goodOl, to: .all)
        let drop = try #require(logged.dropID)
        let again = await model.drop(.stanky, to: .all)
        let other = try #require(again.dropID)
        #expect(model.logEntry(ofDrop: drop)?.id == logged.entry)
        model.deletePoo(drop: drop)
        #expect(model.log.entries.map(\.id) == [again.entry])
        try await wait { (try? await fake.feed(before: nil, limit: 50).items.contains { $0.id == drop }) == false }
        #expect(try await fake.feed(before: nil, limit: 50).items.contains { $0.id == other })
    }

    @Test func oneThatIsntInTheLogStillLeavesEveryFeed() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        let drop = try #require(await model.drop(.goodOl, to: .all).dropID)
        model.deleteLog()
        await model.refreshFeed()
        #expect(model.feed.contains { $0.id == drop })
        #expect(model.logEntry(ofDrop: drop) == nil)
        await fake.setOffline(true)
        model.deletePoo(drop: drop)
        #expect(!model.feed.contains { $0.id == drop })
        await fake.setOffline(false)
        await model.flushOutbox(force: true)
        try await wait { (try? await fake.feed(before: nil, limit: 50).items.contains { $0.id == drop }) == false }
    }

    private func onServer(_ fake: FakePoopalzService) async -> [FeedItem] { (try? await fake.feed(before: nil, limit: 50).items.filter(\.mine)) ?? [] }

    @Test func oneFromEarlierGoesInItsPlaceAndIsntSentAsNews() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        await model.refreshFeed()
        _ = await model.drop(.goodOl, to: .all)
        let at = Date.now.addingTimeInterval(-6 * 86_400)
        model.addEarlier(.giant, at: at, showing: .all)
        #expect(model.log.entries.map(\.type) == [.giant, .goodOl])
        #expect(model.waitingToTell == 0)
        try await wait { model.log.entries.first?.dropID != nil }
        #expect(model.outbox.isEmpty)
        #expect(await fake.dropsMade == 1)
        #expect(await fake.sentEarlier.count == 1)
        #expect(model.feed.last?.type == .giant && model.feed.last?.ourLine == nil)
        #expect(abs(try #require(model.feed.last).at.timeIntervalSince(at)) < 0.01)
        // Kept to yourself, it goes nowhere.
        model.addEarlier(.baby, at: at, showing: .pals([]))
        await model.flushOutbox(force: true)
        #expect(model.log.count == 3)
        #expect(await fake.sentEarlier.count == 1)
    }

    @Test func oneFromEarlierWaitsForSignalHoweverLong() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        await fake.setOffline(true)
        model.addEarlier(.giant, at: .now.addingTimeInterval(-6 * 86_400), showing: .all)
        await model.flushOutbox(force: true)
        #expect(model.outbox.count == 1 && model.tooOld == 0 && model.waitingToTell == 0)
        await fake.setOffline(false)
        await model.logSaved()
        let again = self.model(fake)
        #expect(again.log.entries.map(\.type) == [.giant])
        await again.flushOutbox(force: true)
        #expect(again.outbox.isEmpty)
        #expect(await onServer(fake).map(\.type) == [.giant])
    }

    @Test func aChangedTimeReachesTheServerEvenAfterARelaunch() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        let first = await model.drop(.goodOl, to: .all)
        let second = await model.drop(.giant, to: .all)
        let (one, two) = (Date.now.addingTimeInterval(-2 * 86_400), Date.now.addingTimeInterval(-3 * 86_400))
        await model.refreshFeed()
        model.changeTime(of: second.entry, to: one)
        #expect(model.log.entries.map(\.id) == [second.entry, first.entry])
        #expect(model.feed.filter(\.mine).map(\.id) == [first.dropID, second.dropID])
        try await wait { abs(await self.onServer(fake).last?.at.timeIntervalSince(one) ?? 9) < 0.01 }
        await model.logSaved()

        await fake.setOffline(true)
        model.changeTime(of: second.entry, to: two)
        await model.flushOutbox(force: true)
        await model.logSaved()
        await fake.setOffline(false)
        #expect(abs(await onServer(fake).last?.at.timeIntervalSince(one) ?? 9) < 0.01)
        await self.model(fake).flushOutbox(force: true)
        #expect(abs(await onServer(fake).last?.at.timeIntervalSince(two) ?? 9) < 0.01)
        // Never later than now, and nothing was sent again.
        model.changeTime(of: second.entry, to: .now.addingTimeInterval(86_400))
        #expect(try #require(model.log.entries.last?.at) <= .now)
        #expect(await fake.dropsMade == 2)
        #expect(await fake.sentEarlier.isEmpty)
    }

    /// The app closes after your pals have the new time and before your log does, so your log still says the old one.
    @Test func aChangedTimeThatWasNeverSavedIsTakenBack() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        let entry = await model.drop(.goodOl, to: .all).entry
        await model.logSaved()
        let old = try #require(model.log.entries.first { $0.id == entry }).at
        let new = old.addingTimeInterval(-3 * 86_400)
        logFiles.shut()
        model.changeTime(of: entry, to: new)
        try await wait { abs(await self.onServer(fake).first?.at.timeIntervalSince(new) ?? 9) < 0.01 }
        let again = self.model(fake)
        #expect(again.log.entries.first?.at == old)
        await again.flushOutbox(force: true)
        #expect(abs(await onServer(fake).first?.at.timeIntervalSince(old) ?? 9) < 0.01)
        logFiles.open()
    }

    @Test func aTimeChangedWhileItsOnItsWayWins() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        await fake.holdAnswers(true)
        let sending = Task { await model.drop(.goodOl, to: .all) }
        try await wait { await fake.heldCount == 1 }
        let at = Date.now.addingTimeInterval(-3 * 86_400)
        model.changeTime(of: try #require(model.log.entries.last?.id), to: at)
        await fake.holdAnswers(false)
        #expect(await sending.value.outcome == .sent(recipients: 3))
        try await wait { abs(await self.onServer(fake).first?.at.timeIntervalSince(at) ?? 9) < 0.01 }
        #expect(await onServer(fake).count == 1)
        #expect(model.outbox.isEmpty)
    }

    /// It isn't too old to send: it was only just sent. Its new time follows it.
    @Test func changingTheTimeOfOneThatWaitsStillTellsYourPals() async throws {
        let (model, fake) = await oneWaiting()
        let at = Date.now.addingTimeInterval(-86_400 + 600)
        model.changeTime(of: try #require(model.log.entries.last?.id), to: at)
        #expect(model.waitingToTell == 1)
        await model.flushOutbox(force: true)
        #expect(model.outbox.isEmpty && model.tooOld == 0)
        #expect(await fake.said.map(\.words) == ["first"])
        try await wait { abs(await self.onServer(fake).first?.at.timeIntervalSince(at) ?? 9) < 0.01 }
        #expect(await fake.sentEarlier.isEmpty)
    }

    @Test func oneFromEarlierStartsAnHourAgoOnARoundTime() {
        let now = Date(timeIntervalSince1970: 1_797_789_600 + 7 * 60 + 12)
        #expect(EarlierSheet.start(from: now) == Date(timeIntervalSince1970: 1_797_789_600 - 3600 + 5 * 60))
    }

    @Test func theDeleteQuestionSaysOnlyWhatGoes() {
        let sent = DeletePooQuestion.whatGoes(with: GutLogEntry(type: .goodOl, at: .now, dropID: "d"))
        #expect(sent.contains("your log and your pals' feeds") && sent.contains("notification"))
        let kept = DeletePooQuestion.whatGoes(with: GutLogEntry(type: .goodOl, at: .now))
        #expect(kept.contains("your log") && !kept.contains("pals"))
        let unlogged = DeletePooQuestion.whatGoes(with: nil)
        #expect(!unlogged.contains("log") && unlogged.contains("your pals' feeds") && unlogged.contains("notification"))
    }

    @Test func aDeletedPooThatWasWaitingNeverGoes() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        await fake.setFailNextDrops(1)
        let waiting = await model.drop(.goodOl, to: .all)
        #expect(model.outbox.count == 1)
        model.deletePoo(waiting.entry)
        #expect(model.outbox.isEmpty)
        await model.flushOutbox(force: true)
        #expect(await fake.dropsMade == 0)
    }

    @Test func aPooDeletedOnItsWayIsTakenBack() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await join(model)
        await fake.holdAnswers(true)
        let sending = Task { await model.drop(.goodOl, to: .all) }
        try await wait { await fake.heldCount == 1 }
        model.deletePoo(try #require(model.log.entries.last?.id))
        await fake.holdAnswers(false)
        let drop = try #require(await sending.value.dropID)
        try await wait { (try? await fake.feed(before: nil, limit: 50).items.contains { $0.id == drop }) == false }
        #expect(!model.feed.contains { $0.id == drop })
        #expect(model.log.count == 0)
    }

    @Test func theWheelPicksTheSegmentUnderThePointer() {
        #expect(PooWheel.index(for: 0) == 0)
        #expect(PooWheel.index(for: -PooWheel.segment) == 1)
        #expect(PooWheel.index(for: PooWheel.segment) == PooWheel.types.count - 1)
        #expect(PooWheel.index(for: -PooWheel.segment * Double(PooWheel.types.count)) == 0)
        #expect(PooWheel.index(for: -PooWheel.segment * 0.4) == 0)
    }

    /// A push or the home icon opens the app with no launch arguments, and a test's taps then landed in the live totals (#315).
    @Test func aSimulatorWithNoArgumentsStaysOffTheRealAPI() throws {
        let nobodySaid = try #require(UserDefaults(suiteName: "no-arguments"))
        nobodySaid.removePersistentDomain(forName: "no-arguments")
        #expect(AppConfig.current(nobodySaid).apiBase.host() == "127.0.0.1")
        // It still goes where it's told.
        nobodySaid.set("https://api.example.com", forKey: "PoopalzAPIBase")
        #expect(AppConfig.current(nobodySaid).apiBase.host() == "api.example.com")
        nobodySaid.removePersistentDomain(forName: "no-arguments")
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
