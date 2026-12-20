import Foundation
import Observation
import PoopalzCore
import UIKit
import UserNotifications

/// What the app knows and does. Views read it; tests drive it with the fake API.
@MainActor @Observable
final class AppModel {
    enum Tab: String, Hashable { case wheel, feed, pals, me }

    // Who you are.
    private(set) var account: Account?
    /// Your display name, kept even before the API has made you an account (first run while offline).
    private(set) var displayName: String?
    var isOnboarded: Bool { displayName != nil }

    // The private log: on this device only.
    private(set) var log = GutLog()

    // Social.
    private(set) var pals: [Pal] = []
    private(set) var feed: [FeedItem] = []
    private(set) var feedLoaded = false
    private(set) var feedExhausted = false
    private var nextBefore: String?
    /// A drop a notification tap asked to show.
    var focusedDrop: String?
    /// True when the last call couldn't reach the API.
    private(set) var offline = false

    var tab: Tab = .wheel
    /// An invite code from a link the app was opened with, waiting for the person to confirm.
    var pendingInvite: String?

    let api: any PoopalzService
    private let tokens: any TokenStore
    private let logFile: GutLogFile
    private let outboxFile: OutboxFile
    private let defaults: UserDefaults
    private let now: () -> Date

    init(api: any PoopalzService, tokens: any TokenStore, logFile: GutLogFile, defaults: UserDefaults, now: @escaping () -> Date = Date.init) {
        self.api = api
        self.tokens = tokens
        self.logFile = logFile
        outboxFile = OutboxFile(url: logFile.url.deletingLastPathComponent().appendingPathComponent("outbox.json"))
        self.defaults = defaults
        self.now = now
        displayName = defaults.string(forKey: Keys.name)
        if let data = defaults.data(forKey: Keys.account) { account = try? JSONDecoder.poopalz.decode(Account.self, from: data) }
        if let data = defaults.data(forKey: Keys.pals), let saved = try? JSONDecoder.poopalz.decode([Pal].self, from: data) { pals = saved }
        log = (try? logFile.load()) ?? GutLog()
        outbox = outboxFile.load()
    }

    private enum Keys {
        static let name = "poopalz.name"
        static let account = "poopalz.account"
        static let pals = "poopalz.pals"
        static let pushAsked = "poopalz.pushAsked"
    }

    /// The app as configured by its launch arguments.
    static func live(config: AppConfig = .current()) -> AppModel {
        if config.fakeAPI {
            let suite = "poopalz.fake"
            let defaults = UserDefaults(suiteName: suite)!
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("poopalz-fake", isDirectory: true)
            if config.reset {
                defaults.removePersistentDomain(forName: suite)
                try? FileManager.default.removeItem(at: dir)
            }
            let fake = FakePoopalzService(seed: config.seedPals ? .crowd() : FakePoopalzService.Seed(invites: FakePoopalzService.Seed.crowd().invites))
            let model = AppModel(api: fake, tokens: MemoryTokenStore("fake-token"), logFile: GutLogFile(url: dir.appendingPathComponent("gut-log.json")), defaults: defaults)
            if config.offline { Task { await fake.setOffline(true) } }
            model.watchNetwork()
            if config.seedLog { model.seedDemoLog() }
            if config.skipOnboarding, !model.isOnboarded { Task { await model.createAccount(name: "Ari") } }
            if let tab = config.tab.flatMap(Tab.init(rawValue:)) { model.tab = tab }
            return model
        }
        let tokens = KeychainTokenStore()
        let api = HTTPPoopalzService(base: config.apiBase, tokens: tokens)
        let file = (try? GutLogFile.standard()) ?? GutLogFile(url: FileManager.default.temporaryDirectory.appendingPathComponent("gut-log.json"))
        let model = AppModel(api: api, tokens: tokens, logFile: file, defaults: .standard)
        if config.reset { model.wipeLocal() }
        model.watchNetwork()
        if let tab = config.tab.flatMap(Tab.init(rawValue:)) { model.tab = tab }
        return model
    }

    // MARK: Account

    /// Makes your account. If the API can't be reached you still get in: the log works offline and we try again later.
    @discardableResult
    func createAccount(name: String) async -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return false }
        displayName = name
        defaults.set(name, forKey: Keys.name)
        return await ensureAccount()
    }

    /// Creates the API account if we have a name but no account yet.
    @discardableResult
    func ensureAccount() async -> Bool {
        if account != nil { return true }
        guard let displayName else { return false }
        do {
            let created = try await api.createAccount(name: displayName)
            if let token = created.token { tokens.setToken(token) }
            var saved = created
            saved.token = nil
            setAccount(saved)
            offline = false
            Task { await refreshPals() }
            return true
        } catch {
            noteFailure(error)
            return false
        }
    }

    private func setAccount(_ account: Account?) {
        self.account = account
        if let account, let data = try? JSONEncoder.poopalz.encode(account) {
            defaults.set(data, forKey: Keys.account)
        } else {
            defaults.removeObject(forKey: Keys.account)
        }
    }

    func rename(_ name: String) async throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        displayName = name
        defaults.set(name, forKey: Keys.name)
        if account != nil { setAccount(try await api.updateMe(name: name)) }
    }

    /// Deletes your account on the server and everything on this phone.
    func deleteAccount() async throws {
        if account != nil {
            do {
                try await api.deleteMe()
            } catch let error as PoopalzServiceError where error.isUnauthorized {
                // Already gone on the server.
            }
        }
        wipeLocal()
    }

    /// Deletes the private log only.
    func deleteLog() {
        log.removeAll()
        try? logFile.delete()
    }

    func wipeLocal() {
        tokens.setToken(nil)
        setAccount(nil)
        displayName = nil
        defaults.removeObject(forKey: Keys.name)
        defaults.removeObject(forKey: Keys.pals)
        defaults.removeObject(forKey: Keys.pushAsked)
        pals = []
        feed = []
        feedLoaded = false
        deleteLog()
        retry?.cancel()
        outbox.removeAll()
        saveOutbox()
        tab = .wheel
    }

    var inviteURL: URL? { account.map { InviteLink.url(for: $0.inviteCode) } }

    // MARK: Drops

    enum DropOutcome: Equatable {
        /// Sent; the API says how many pals it reached.
        case sent(recipients: Int?)
        /// Logged privately and waiting in the outbox to tell your pals.
        case queued
        /// Logged privately, but the API refused to share it (say, a pal was removed).
        case loggedOnly(String)
    }

    static let queuedWords = "Will tell your pals when you're back online."

    /// Drops waiting to be sent. Holds the kind, who to tell and when; never health details.
    private(set) var outbox = Outbox()
    private var flushing = false
    private var retry: Task<Void, Never>?
    private var network: NetworkWatcher?

    /// Watches for the network coming back, then sends the outbox.
    func watchNetwork() {
        network = NetworkWatcher { [weak self] in
            Task { await self?.flushOutbox(force: true) }
        }
    }

    /// Logs the drop privately first, then tells your pals. If that can't happen now, it waits in the outbox.
    /// Returns the log entry, so details can be added.
    func drop(_ type: PooType, to audience: Audience) async -> (entry: UUID, outcome: DropOutcome) {
        let entry = GutLogEntry(type: type, at: now())
        log.add(entry)
        saveLog()
        let queued = OutboxDrop(type: type, audience: audience, at: entry.at, logEntry: entry.id)
        guard await ensureAccount() else {
            enqueue(queued)
            return (entry.id, .queued)
        }
        do {
            let drop = try await api.sendDrop(type: type, to: audience, clientID: queued.id, at: nil)
            delivered(drop, logEntry: entry.id)
            offline = false
            return (entry.id, .sent(recipients: drop.recipientCount))
        } catch {
            noteFailure(error)
            switch Outbox.disposition(for: error) {
            case .retry:
                enqueue(queued)
                return (entry.id, .queued)
            case .drop:
                return (entry.id, .loggedOnly("Logged privately. \(error.localizedDescription)"))
            }
        }
    }

    private func delivered(_ drop: Drop, logEntry: UUID?) {
        if let logEntry {
            log.update(logEntry) { $0.dropID = drop.id }
            saveLog()
        }
        let me = account.map { PersonRef(id: $0.id, name: $0.name, handle: $0.handle) } ?? PersonRef(id: "me", name: displayName ?? "You")
        if !feed.contains(where: { $0.id == drop.id }) {
            feed.insert(FeedItem(id: drop.id, from: me, type: drop.type, at: drop.at, mine: true), at: 0)
            feed.sort { $0.at > $1.at }
        }
    }

    private func enqueue(_ drop: OutboxDrop) {
        var drop = drop
        drop.attempts = 1
        drop.nextAttempt = now().addingTimeInterval(Outbox.backoff(attempts: 1))
        outbox.add(drop)
        saveOutbox()
        scheduleRetry()
    }

    private func saveOutbox() { try? outboxFile.save(outbox) }

    /// Sends what's waiting: on launch, on foreground, when the network comes back (`force`), and on each backoff.
    /// The client id makes a resend safe: the API answers a repeat with the original drop.
    func flushOutbox(force: Bool = false) async {
        guard !flushing, !outbox.isEmpty else { return }
        flushing = true
        defer { flushing = false }
        if !outbox.pruneStale(now: now()).isEmpty { saveOutbox() }
        guard await ensureAccount() else {
            for item in outbox.due(now: now(), force: true) { outbox.failed(item.id, now: now()) }
            saveOutbox()
            scheduleRetry()
            return
        }
        for item in outbox.due(now: now(), force: force) {
            do {
                let drop = try await api.sendDrop(type: item.type, to: item.audience, clientID: item.id, at: item.at)
                outbox.remove(item.id)
                delivered(drop, logEntry: item.logEntry)
                offline = false
            } catch {
                noteFailure(error)
                switch Outbox.disposition(for: error) {
                case .retry: outbox.failed(item.id, now: now())
                case .drop: outbox.remove(item.id)
                }
                if (error as? PoopalzServiceError) == .unreachable {
                    // Still offline: the rest wait too.
                    for rest in outbox.due(now: now(), force: true) where rest.id != item.id { outbox.failed(rest.id, now: now()) }
                    break
                }
            }
        }
        saveOutbox()
        scheduleRetry()
    }

    private func scheduleRetry() {
        retry?.cancel()
        guard let next = outbox.nextAttempt else { return }
        let wait = max(1, next.timeIntervalSince(now()))
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            await self?.flushOutbox()
        }
    }

    /// Adds the private details to a logged drop. Never sent anywhere.
    func addDetails(to id: UUID, bristol: BristolType?, notices: Set<GutNotice>) {
        log.update(id) {
            $0.bristol = bristol
            $0.notices = notices
        }
        saveLog()
    }

    private func saveLog() { try? logFile.save(log) }

    var streak: Int { log.streak(asOf: now()) }
    var report: GutReport { GutReport(log: log, asOf: now()) }
    var redFlags: [RedFlag] { RedFlag.check(log, asOf: now()) }

    // MARK: Pals

    func refreshPals() async {
        guard account != nil else { return }
        do {
            pals = try await api.pals()
            savePals()
            offline = false
        } catch { noteFailure(error) }
    }

    func addPal(code input: String) async throws -> Pal {
        guard let code = InviteLink.code(fromInput: input) else {
            throw PoopalzServiceError.api(status: 400, code: "bad_code", message: "That doesn't look like a pal code.")
        }
        guard await ensureAccount() else { throw PoopalzServiceError.unreachable }
        let pal = try await api.addPal(inviteCode: code)
        if !pals.contains(where: { $0.id == pal.id }) { pals.append(pal) }
        savePals()
        return pal
    }

    func removePal(_ pal: Pal) async throws {
        try await api.removePal(id: pal.id)
        pals.removeAll { $0.id == pal.id }
        savePals()
    }

    private func savePals() {
        if let data = try? JSONEncoder.poopalz.encode(pals) { defaults.set(data, forKey: Keys.pals) }
    }

    /// Handles a link the app was opened with: a pal invite waits for the person to say yes.
    func open(_ url: URL) {
        guard let code = InviteLink.code(from: url) else { return }
        if code == account?.inviteCode { return }
        pendingInvite = code
        tab = .pals
    }

    // MARK: Feed

    static let pageSize = 30

    func refreshFeed() async {
        guard await ensureAccount() else { feedLoaded = true; return }
        do {
            let page = try await api.feed(before: nil, limit: Self.pageSize)
            feed = page.items
            nextBefore = page.nextBefore
            feedExhausted = page.nextBefore == nil
            offline = false
        } catch { noteFailure(error) }
        feedLoaded = true
    }

    func loadMoreFeed() async {
        guard !feedExhausted, let nextBefore else { return }
        do {
            let page = try await api.feed(before: nextBefore, limit: Self.pageSize)
            feed += page.items.filter { item in !feed.contains { $0.id == item.id } }
            self.nextBefore = page.nextBefore
            feedExhausted = page.nextBefore == nil
        } catch { noteFailure(error) }
    }

    /// Your one reaction on a drop: a new emoji replaces your old one, and the same emoji again takes it off.
    func react(to item: FeedItem, with emoji: ReactionEmoji) async throws {
        guard let index = feed.firstIndex(where: { $0.id == item.id }) else { return }
        let meID = account?.id ?? "me"
        let before = feed[index].reactions
        let removing = before.contains { $0.from.id == meID && $0.emoji == emoji.rawValue }
        feed[index].reactions.removeAll { $0.from.id == meID }
        if !removing {
            feed[index].reactions.append(Reaction(from: PersonRef(id: meID, name: displayName ?? "You"), emoji: emoji.rawValue, at: now()))
        }
        do {
            if removing { try await api.unreact(dropID: item.id) } else { try await api.react(dropID: item.id, emoji: emoji.rawValue) }
        } catch {
            if let index = feed.firstIndex(where: { $0.id == item.id }) { feed[index].reactions = before }
            noteFailure(error)
            throw error
        }
    }

    /// A notification was tapped: show its drop in the feed.
    func open(push route: PushRoute) {
        tab = .feed
        focusedDrop = route.dropID
        Task { await refreshFeed() }
    }

    // MARK: Push

    var pushAsked: Bool { defaults.bool(forKey: Keys.pushAsked) }

    /// Asks for notifications after the friendly pre-prompt, then registers with APNs.
    func enableNotifications() async -> Bool {
        defaults.set(true, forKey: Keys.pushAsked)
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
        if granted { UIApplication.shared.registerForRemoteNotifications() }
        return granted
    }

    func skipNotifications() { defaults.set(true, forKey: Keys.pushAsked) }

    /// Re-registers on launch when notifications are already allowed, so a new token reaches the API.
    func registerForPushIfAllowed() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        if settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional {
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    /// Sends the APNs token to the API. Without the aps-environment entitlement this is never called, and that's fine.
    func didRegister(deviceToken: Data) async {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        guard await ensureAccount() else { return }
        try? await api.registerDevice(apnsToken: hex, environment: AppConfig.apnsEnvironment)
    }

    // MARK: Errors

    private func noteFailure(_ error: any Error) {
        if let error = error as? PoopalzServiceError {
            if error == .unreachable { offline = true }
            if case .api(401, _, _) = error {
                // The account is gone on the server: keep the name and log, make a fresh account next time.
                tokens.setToken(nil)
                setAccount(nil)
            }
        }
    }

    // MARK: Demo

    /// A few weeks of drops, for screenshots.
    func seedDemoLog() {
        guard log.entries.isEmpty else { return }
        let types: [PooType] = [.goodOl, .perfect, .coffee, .goodOl, .pizza, .giant, .goodOl, .beer, .perfect, .spicy, .goodOl, .gassy]
        let start = now()
        for day in 1..<30 {
            let type = types[day % types.count]
            let bristol: BristolType? = day % 3 == 0 ? (day % 2 == 0 ? .four : .three) : nil
            log.add(GutLogEntry(type: type, at: start.addingTimeInterval(-Double(day) * 86_400 + 3600), bristol: bristol))
        }
        log.add(GutLogEntry(type: .watery, at: start.addingTimeInterval(-3 * 3600), bristol: .six))
        saveLog()
    }
}
