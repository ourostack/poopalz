import Foundation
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

    @Test func firstRunMakesAnAccount() async {
        let model = model()
        #expect(!model.isOnboarded)
        #expect(await model.createAccount(name: "  Ari "))
        #expect(model.isOnboarded)
        #expect(model.account?.name == "Ari")
        #expect(model.inviteURL?.absoluteString.hasPrefix("https://poopalz.com/p/") == true)
    }

    @Test func firstRunOfflineStillGetsYouIn() async {
        let fake = FakePoopalzService()
        await fake.setOffline(true)
        let model = model(fake)
        #expect(await model.createAccount(name: "Ari") == false)
        #expect(model.isOnboarded)
        #expect(model.account == nil)
        #expect(model.offline)
        await fake.setOffline(false)
        #expect(await model.ensureAccount())
        #expect(model.account != nil)
    }

    @Test func aDropLogsPrivatelyAndTellsPals() async {
        let model = model()
        await model.createAccount(name: "Ari")
        let result = await model.drop(.goodOl, to: .all)
        #expect(result.outcome == .sent(recipients: 3))
        #expect(model.log.count == 1)
        #expect(model.log.entries[0].dropID != nil)
        #expect(model.feed.first?.mine == true)
    }

    @Test func offlineDropsStillLog() async {
        let fake = FakePoopalzService()
        let model = model(fake)
        await model.createAccount(name: "Ari")
        await fake.setOffline(true)
        let result = await model.drop(.watery, to: .all)
        #expect(result.outcome == .queued)
        #expect(model.log.count == 1)
        #expect(model.outbox.count == 1)
    }

    @Test func theOutboxSendsOnceWhenBackOnline() async {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await model.createAccount(name: "Ari")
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
        await model.createAccount(name: "Ari")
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
        await model.createAccount(name: "Ari")
        await fake.setOffline(true)
        _ = await model.drop(.coffee, to: .pals(["pal-ethan"]))
        let relaunched = self.model(fake)
        #expect(relaunched.outbox.items.map(\.audience) == [.pals(["pal-ethan"])])
        await fake.setOffline(false)
        await relaunched.flushOutbox(force: true)
        #expect(relaunched.outbox.isEmpty)
    }

    @Test func deletingTheAccountEmptiesTheOutbox() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let model = model(fake)
        await model.createAccount(name: "Ari")
        await fake.setOffline(true)
        _ = await model.drop(.coffee, to: .all)
        await fake.setOffline(false)
        await fake.setFailNextDrops(0)
        try await model.deleteAccount()
        #expect(model.outbox.isEmpty)
    }

    @Test func detailsStayOnThePhone() async {
        let model = model()
        await model.createAccount(name: "Ari")
        let result = await model.drop(.baby, to: .all)
        model.addDetails(to: result.entry, bristol: .two, notices: [.blood])
        #expect(model.log.entries[0].bristol == .two)
        #expect(model.redFlags == [.noticed(.blood)])
        // A fresh model reads the same log back from disk.
        let again = self.model()
        #expect(again.log.entries[0].notices == [.blood])
    }

    @Test func palsAddByCodeOrLinkAndRemove() async throws {
        let model = model()
        await model.createAccount(name: "Ari")
        await model.refreshPals()
        #expect(model.pals.count == 3)
        let oren = try await model.addPal(code: "https://poopalz.com/p/OREN4242")
        #expect(oren.name == "Oren")
        #expect(model.pals.count == 4)
        try await model.removePal(oren)
        #expect(model.pals.count == 3)
        await #expect(throws: PoopalzServiceError.self) { _ = try await model.addPal(code: "nope nope") }
    }

    @Test func anInviteLinkWaitsForYes() async {
        let model = model()
        await model.createAccount(name: "Ari")
        model.open(URL(string: "https://poopalz.com/p/oren4242")!)
        #expect(model.pendingInvite == "oren4242")
        #expect(model.tab == .pals)
        model.pendingInvite = nil
        model.open(URL(string: "https://example.com/p/oren4242")!)
        #expect(model.pendingInvite == nil)
    }

    @Test func oneReactionEachAndTapAgainToTakeItOff() async throws {
        let model = model()
        await model.createAccount(name: "Ari")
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
        await model.createAccount(name: "Ari")
        _ = await model.drop(.goodOl, to: .all)
        try await model.deleteAccount()
        #expect(!model.isOnboarded)
        #expect(model.account == nil)
        #expect(model.log.count == 0)
        #expect(model.pals.isEmpty)
    }

    @Test func deletingTheLogKeepsTheAccount() async {
        let model = model()
        await model.createAccount(name: "Ari")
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
