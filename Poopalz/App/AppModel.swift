import AccountKit
import AppProofKit
import Foundation
import Observation
import OuroIdeas
import PoopalzCore
import SwiftUI
import UIKit
import UserNotifications
import notify

extension AppProof: @retroactive RequestProver {}

/// When to get this phone's proof ready, and when it's somebody else's turn.
struct RealApp {
    var prepare: @MainActor () -> Void
    var startOver: @MainActor () -> Void

    init(prepare: @escaping @MainActor () -> Void, startOver: @escaping @MainActor () -> Void) {
        (self.prepare, self.startOver) = (prepare, startOver)
    }

    init(_ proof: AppProof) {
        self.init(prepare: { Task { await proof.prepare() } }, startOver: { Task { await proof.startOver() } })
    }
}

/// What the app knows and does. Views read it; tests drive it with the fake API.
@MainActor @Observable
final class AppModel {
    enum Tab: String, Hashable { case wheel, feed, pals, me }

    // Who you are.
    private(set) var account: Account?
    /// Counts sign-ins, so a late answer to an earlier one isn't taken for this one's.
    private var session = 0
    /// Your display name, kept even before the API has made you an account (first run while offline).
    private(set) var displayName: String?
    /// Signed in, with the first-run steps behind you.
    private(set) var isOnboarded = false
    /// Where first run is. Signing out, or updating from a build before sign-in, starts at `.signIn`.
    var step: OnboardingStep = .hello
    /// Who sent the invite waiting in `pendingInvite`.
    private(set) var inviter: Inviter?
    /// The invite you opened is old or was changed. The page says so until you close it, also after iOS closed the app before you saw it.
    private(set) var inviteIsDead = false { didSet { defaults.set(inviteIsDead, forKey: Keys.inviteIsDead) } }
    /// Counts dead invites, so the page comes back to the note when another one is opened.
    private(set) var deadInvites = 0
    /// The latest time an invite was asked about, while its offer still waits a moment for the answer: a dead one never shows it.
    private var asking: Int?
    private var asks = 0
    /// How long the offer waits.
    var answerPatience: Duration = .seconds(1)
    /// Whether to ask if you want the pal behind `pendingInvite`.
    var offersInvite: Bool { pendingInvite != nil && asking == nil }
    /// Why the last sign-in or invite link didn't work, for the step you're on.
    private(set) var stepError: String?
    /// Proves who you are while you pick a name and handle.
    private var proof: String?
    /// Handles you've asked to join with that the server hasn't refused. One may be yours by now, so "taken" isn't said about it.
    private var unansweredHandles: Set<String> = []
    /// What a pal could find you by once you've joined.
    private(set) var foundBy: [String] = []
    /// The first name Apple gave when you signed in, to fill in for you. Apple only ever says it once.
    private(set) var appleName = ""
    private var apnsToken: String?

    /// Someone you texted an invite to.
    struct Invitee: Codable, Equatable {
        var name: String
        /// The phone number or email it went to.
        var contact: String
        /// Their email, when your contacts has one, so the invite is waiting if they sign up with that instead.
        var email: String?
        var nudgedAt: Date?
        /// True from when the text went until the server knows who it went to.
        var unsaid: Bool?
    }

    /// Someone you invited, and how far they've got.
    struct Invited: Identifiable, Equatable {
        enum Status: Equatable { case sent(Date), opened, here, pals }
        /// The invite's code, or "@handle" for someone you asked by handle.
        var id: String
        var name: String
        var status: Status
        /// The invite, when there's one to take back.
        var invite: Invite?
        var nudgedAt: Date?
    }

    enum OnboardingStep: Equatable { case hello, signIn, profile, duo, notifications }

    // The private log: on this phone, with a locked copy on the server.
    private(set) var log = GutLog()

    // Social.
    private(set) var pals: [Pal] = []
    /// False on a new phone until they've loaded, when nobody listed doesn't mean nobody to tell.
    private(set) var knowsPals = false
    var isAlone: Bool { knowsPals && pals.isEmpty }
    /// People who asked to be your pal.
    private(set) var requests: [Pal] = []
    /// Pals of your pals who let pals find them.
    private(set) var suggestions: [Suggestion] = []
    /// Invites you made for one person who hasn't joined yet, newest first.
    private(set) var waiting: [Invite] = []
    /// People you asked by handle who haven't said yes yet.
    private(set) var asked: [Pal] = []
    /// Who joined with one of your invites.
    private var joinedIDs: Set<String> = []
    /// Who each invite is for, by code, and who you asked, by "@handle". It stays on this phone.
    private(set) var invited: [String: Invitee] = [:]
    /// Who has just joined from your invite, until it's been celebrated.
    var justJoined: Pal?
    /// Where the last poo whose "How'd it go?" was closed empty is kept.
    private var skippedKey: String { "\(Keys.detailsSkipped).\(logID ?? "")" }
    /// The same one, here so the line under the wheel goes as soon as you've closed it.
    private var skipped: UUID?
    /// The reason to ask for notifications now, while the question is up.
    var pushAsk: PushAsk?
    /// Whether this phone hears about your pals. Nil until it's known.
    private(set) var pings: Pings?
    /// Whether the last try to register this phone for pushes worked. Nil until one has.
    private var registered: Bool?
    private(set) var feed: [FeedItem] = []
    private(set) var feedLoaded = false
    private(set) var feedExhausted = false
    private var nextBefore: String?
    /// A drop a notification tap asked to show.
    var focusedDrop: String?
    /// The last drop a notification tap was about. Its "Me too!" stays, however long ago it was.
    private(set) var tappedDrop: String?
    /// The loo you came in to on a pal's push.
    private(set) var visiting: PlayRoom?
    private var knocking: Task<Void, Never>?
    /// A drop sent from somewhere other than the wheel, for the wheel to celebrate.
    var landed: WheelScreen.Celebration?
    /// Pals' drops you've said "me too" to.
    private(set) var joinedIn: Set<String> = []
    /// True when the last call couldn't reach the API.
    private(set) var offline = false

    var tab: Tab = .wheel {
        didSet {
            guard tab != oldValue else { return }
            visit += 1
            ideasAsked = false
        }
    }
    /// Counts page turns. A sheet belongs to the visit it was opened on; see `sheet(_:)`.
    private(set) var visit = 0
    /// An invite code from a link the app was opened with, waiting for the person to confirm.
    var pendingInvite: String? { didSet { defaults.set(pendingInvite, forKey: Keys.pendingInvite) } }

    /// Whether the sheet opened on `visit` is up. Folding the Duo keeps it open; turning to another page closes it for
    /// good. An open Duo's facing page still takes taps, so you can leave a page with its sheet up, and the kept value
    /// would open that sheet again whenever you came back.
    func sheet(_ opened: Binding<Int?>) -> Binding<Bool> {
        Binding(get: { opened.wrappedValue == self.visit }, set: { opened.wrappedValue = $0 ? self.visit : nil })
    }

    let api: any PoopalzService
    let telemetry: Telemetry
    private let poopingLines: PoopingLines
    let pictures: Pictures
    let backup: LogBackup
    let bowl: InnerBowl
    let privatePictures: PrivatePictures
    /// Your idea board. Nil while nobody's signed in, or our server hasn't said which one is yours.
    private(set) var ideas: Ideas?
    /// A tap on its news. Me opens it once it's there, unless you've turned to another page or left by then.
    var ideasAsked = false
    private let ideaBoards: IdeaBoards?
    private var showing: Task<Void, Never>?
    private var backingUp: Task<Void, Never>?
    private let tokens: any TokenStore
    private let permission: PushPermission
    private let whereabouts: @MainActor (_ asking: Bool) async -> Whereabouts
    /// The main file, which is one person's: see `file(of:)`.
    private let logFile: GutLogFile
    /// Whose `log` is: whoever is signed in, or the last person here. Nil until someone signs in.
    private var logID: String? { didSet { defaults.set(logID ?? "", forKey: Keys.lastHere) } }
    /// Whether `log` has something in it that its file couldn't take, as when the phone is full.
    private(set) var logUnsaved = false
    /// What saves `log`. Every change goes through it: see `changeLog`.
    @ObservationIgnored private var saver: SavedLog!
    /// That one, and any other with something left to do, such as a log whose person has signed out since. By file.
    @ObservationIgnored private var savers: [URL: SavedLog] = [:]
    /// Whether any of them has something to save or delete now.
    var isSaving: Bool { savers.values.contains(where: \.busy) }
    /// Held while one has.
    @ObservationIgnored private(set) var savingTime: ExtraTime?
    private let beforeLogFile: @MainActor () async -> Void
    private let outboxFile: OutboxFile
    private let defaults: UserDefaults
    private let now: () -> Date
    /// Whether this iOS takes the ready-made "pooping?" shortcut, automation and all.
    let hasReadyMade: Bool
    static var systemHasReadyMade: Bool { if #available(iOS 27, *) { true } else { false } }

    /// Shows the API this is the real app. Nil when the API is a fake.
    @ObservationIgnored var realApp: RealApp?

    init(api: any PoopalzService, tokens: any TokenStore, logFile: GutLogFile, defaults: UserDefaults, logKeys: any LogKeyStore = MemoryLogKeyStore(), ideaBoards: IdeaBoards? = nil, permission: PushPermission = .system, whereabouts: @escaping @MainActor (_ asking: Bool) async -> Whereabouts = Whereabouts.now(asking:), hasReadyMade: Bool = AppModel.systemHasReadyMade, now: @escaping () -> Date = Date.init, beforeLogFile: @escaping @MainActor () async -> Void = {}) {
        self.api = api
        self.hasReadyMade = hasReadyMade
        self.tokens = tokens
        self.permission = permission
        self.whereabouts = whereabouts
        rememberingWhere = defaults.dictionary(forKey: Keys.rememberWhere) as? [String: Date] ?? [:]
        whereStopped = defaults.dictionary(forKey: Keys.whereStopped) as? [String: Date] ?? [:]
        whereStopSeen = defaults.dictionary(forKey: Keys.whereStopSeen) as? [String: Date] ?? [:]
        self.logFile = logFile
        outboxFile = OutboxFile(url: logFile.url.deletingLastPathComponent().appendingPathComponent("outbox.json"))
        self.defaults = defaults
        self.now = now
        self.beforeLogFile = beforeLogFile
        self.ideaBoards = ideaBoards
        backup = LogBackup(api: api, keys: logKeys, defaults: defaults, now: now)
        privatePictures = PrivatePictures(beside: logFile.url)
        bowl = InnerBowl(keys: logKeys, defaults: defaults)
        telemetry = Telemetry(api: api, defaults: defaults, folder: logFile.url.deletingLastPathComponent())
        poopingLines = PoopingLines(defaults: defaults, telemetry: telemetry)
        pictures = Pictures(api: api)
        lastLines = defaults.dictionary(forKey: Keys.lastLines) as? [String: Int] ?? [:]
        displayName = defaults.string(forKey: Keys.name)
        pendingInvite = defaults.string(forKey: Keys.pendingInvite)
        inviteIsDead = defaults.bool(forKey: Keys.inviteIsDead)
        if let data = defaults.data(forKey: Keys.account) { account = try? JSONDecoder.poopalz.decode(Account.self, from: data) }
        if let data = defaults.data(forKey: Keys.pals), let saved = try? JSONDecoder.poopalz.decode([Pal].self, from: data) { (pals, knowsPals) = (saved, true) }
        logID = defaults.string(forKey: Keys.lastHere).map { $0.isEmpty ? nil : $0 } ?? defaults.string(forKey: Keys.logOwner)
        if logID != nil, isSignedIn { logID = account?.id }
        if !logFile.loose.exists { [Keys.looseOwner, Keys.looseHad].forEach(defaults.removeObject) }
        tidyLoose()
        use(file(of: logID))
        // The app closed before all of theirs was in one file. Whoever hasn't claimed theirs yet waits for `syncLog`.
        if logID != nil { claimLog() }
        loadWaiting()
        openIdeas()
        isOnboarded = account?.signIns?.isEmpty == false && defaults.bool(forKey: Keys.onboarded)
        if account != nil, !isOnboarded { step = isSignedIn ? .duo : .signIn }
        poopingOffer = defaults.string(forKey: Keys.poopingOffer).flatMap(PoopingOffer.init)
        pictures.drew = { [weak self] in
            self?.telemetry.used(.drawing)
            self?.earn(.poocasso)
        }
    }

    var isSignedIn: Bool { account?.signIns?.isEmpty == false }

    private enum Keys {
        static let name = "poopalz.name"
        static let account = "poopalz.account"
        static let pals = "poopalz.pals"
        static let sawReactions = "poopalz.sawReactions"
        static let sawStreaks = "poopalz.sawStreaks"
        static let ownWords = "poopalz.ownWords"
        static let lastLines = "poopalz.lastLines"
        /// Each account's own is this with its id on the end. Builds up to 1.0 kept one for the whole phone.
        static let invited = "poopalz.invited"
        /// Whose the main log file is.
        static let logOwner = "poopalz.logOwner"
        /// Whose log was open last, or "" for nobody's.
        static let lastHere = "poopalz.lastHere"
        /// Who the loose log is going to, from when they sign in until it's all in theirs.
        static let looseOwner = "poopalz.looseOwner"
        /// What in the loose log is known to be someone's.
        static let looseHad = "poopalz.looseHad"
        static let pushAsked = "poopalz.pushAsked"
        static let pushAskedAtDrop = "poopalz.pushAskedAtDrop"
        static let onboarded = "poopalz.onboarded"
        static let detailsSkipped = "poopalz.detailsSkipped"
        static let linkSecret = "poopalz.linkSecret"
        static let rememberWhere = "poopalz.rememberWhere"
        static let whereStopped = "poopalz.whereStopped"
        static let whereStopSeen = "poopalz.whereStopSeen"
        /// Each account's own is this with its id on the end.
        static let toShow = "poopalz.toShow"
        /// Each account's own is this with its id on the end.
        static let tooOld = "poopalz.tooOld"
        static let toDelete = "poopalz.toDelete"
        /// Each account's own is this with its id on the end.
        static let findableToSend = "poopalz.findableToSend"
        /// Followed by the account id: log entries whose drops the server still has at an old time.
        static let toMove = "poopalz.toMove"
        static let pendingInvite = "poopalz.pendingInvite"
        static let inviteIsDead = "poopalz.inviteIsDead"
        static let poopingOffer = "poopalz.poopingOffer"
        static let askedPooping = "poopalz.askedPooping"
        static let ranPooping = "poopalz.ranPooping"
        static let zones = "poopalz.zones"
        static let usedAnotherAPI = "poopalz.usedAnotherAPI"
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
            var seed = FakePoopalzService.Seed.crowd()
            if !config.seedPals { (seed.pals, seed.feed) = ([], []) }
            if !config.seedPals, !config.invited { (seed.requests, seed.suggestions) = ([], []) }
            // A drop of your own that everybody reacted to, with the longest name there can be.
            if UserDefaults.standard.bool(forKey: "PoopalzReactions") {
                let names = [("Felix", "🙌"), ("Bartholomew Featherstone", "🙌"), ("Maya", "🙌"), ("Dana", "🙌"), ("Theo", "🔥"), ("Oren", "😂")]
                seed.feed.insert(FeedItem(id: "d0", from: PersonRef(id: "me", name: "Robin"), type: .explosive, at: .now, mine: true, reactions: names.map {
                    Reaction(from: PersonRef(id: "pal-\($0.0)", name: $0.0), emoji: Chosen($0.1), at: .now)
                }), at: 0)
            }
            // Felix reacted to your last one while you were away.
            if UserDefaults.standard.bool(forKey: "PoopalzEarlier") {
                defaults.set(Date.distantPast, forKey: Keys.sawReactions)
                seed.feed.append(FeedItem(id: "d9", from: PersonRef(id: "me", name: "Robin"), type: .coffee, at: .now - 4 * 3600, mine: true, reactions: [Reaction(from: PersonRef(id: "pal-felix", name: "Felix"), emoji: "😂", at: .now - 600)]))
            }
            if config.seedInvites {
                let soon = Date().addingTimeInterval(-3 * 3600)
                seed.made = [Invite(code: "invitekim", at: soon), Invite(code: "invitesam", at: soon, openedAt: soon), Invite(code: "invitenoa", at: soon, here: true)]
                if config.seedPals {
                    seed.pals[0].since = soon
                    seed.made.append(Invite(code: "invitefelix", at: soon, joinedId: seed.pals[0].id))
                }
            }
            // Opened again, the phone still has its account, so the fake must know it too. Otherwise its first answer signs you out.
            let saved = defaults.data(forKey: Keys.account).flatMap { try? JSONDecoder.poopalz.decode(Account.self, from: $0) }
            let fake = FakePoopalzService(seed: seed, account: saved, holdingReads: config.holdAnswers)
            if config.holdAnswers {
                var token: Int32 = 0
                notify_register_dispatch(AppConfig.letAnswersGo, &token, .main) { _ in
                    Task { if await fake.letReadsGo() > 0 { notify_post(AppConfig.answersWent) } }
                }
            }
            // `-PoopalzPings real` asks the simulator itself, so a notification can really show.
            let askedPings = UserDefaults.standard.string(forKey: "PoopalzPings")
            let pretendPings = askedPings.flatMap(Pings.init) ?? (config.skipOnboarding && askedPings != "real" ? .on : nil)
            let model = AppModel(api: fake, tokens: MemoryTokenStore("fake-token"), logFile: GutLogFile(url: dir.appendingPathComponent("gut-log.json")), defaults: defaults,
                                 ideaBoards: config.ideasBoard.map { .service($0, at: config.ideasBase) } ?? .pretend(offline: UserDefaults.standard.bool(forKey: "PoopalzIdeasOffline"), finished: UserDefaults.standard.string(forKey: "PoopalzIdeaIsIn")), permission: pretendPings.map { .pretend($0) } ?? .system,
                                 hasReadyMade: UserDefaults.standard.object(forKey: "PoopalzReadyMade") == nil ? systemHasReadyMade : UserDefaults.standard.bool(forKey: "PoopalzReadyMade"), now: fakeNow())
            // As if Shortcuts had just run it, which no test here can make it do.
            if UserDefaults.standard.bool(forKey: "PoopalzRanPooping") { defaults.set(try? JSONEncoder().encode(PoopingAskRun(at: .now, showed: true, before: nil)), forKey: Keys.ranPooping) }
            // The new fake has no backup, which would look like another phone turning it off.
            if let id = saved?.id, !model.backup.isOff(accountID: id) { model.backup.forget(accountID: id) }
            let crowd = UserDefaults.standard.integer(forKey: "PoopalzCrowd")
            if crowd > 1 { Task { await fake.setCrowd(crowd, watching: UserDefaults.standard.bool(forKey: "PoopalzWatching")) } }
            let findableFails = UserDefaults.standard.integer(forKey: "PoopalzFindableFails")
            if findableFails > 0 { Task { await fake.setFailNextFindable(findableFails) } }
            if let elsewhere = UserDefaults.standard.string(forKey: "PoopalzElsewhere").flatMap(FakePoopalzService.Elsewhere.init) { Task { await fake.setElsewhere(elsewhere) } }
            if UserDefaults.standard.bool(forKey: "PoopalzPicture"), let png = UIImage(named: PalPose.highFive.rawValue).flatMap(Pictures.small) {
                Task {
                    await fake.keep(png, as: "a-picture")
                    await fake.add(Reaction(from: PersonRef(id: "pal-felix", name: "Felix"), emoji: Chosen(picture: "a-picture"), at: .now), to: "d3")
                }
            }
            // Felix shows you how his went. Theo hasn't updated.
            if UserDefaults.standard.bool(forKey: "PoopalzBowl"), let his = ShownDetails(GutLogEntry(type: .stanky, at: .now, bristol: .six, notices: [.bloating], ate: [.spicy, .booze])) {
                Task {
                    await fake.setBowl(["pal-felix", "pal-maya"])
                    await fake.palShows(his, of: "d1")
                }
            }
            if config.offline { Task { await fake.setOffline(true) } }
            model.watchNetwork()
            if config.seedLog { model.seedDemoLog() }
            Task {
                // The fake's emailed link opens when you come back to the app, as if from your mail.
                await fake.onLink { url in
                    Task { @MainActor in
                        for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification).map({ _ in }) { return model.open(url) }
                    }
                }
                if config.lostKey { await fake.setLockedLog(LockedLog(version: 1, keyId: "0123456789abcdef", blob: "AQ")) }
                if config.skipOnboarding || config.seedInvites, !model.isOnboarded {
                    // Past first run, so past being asked.
                    if config.skipOnboarding {
                        defaults.set(true, forKey: Keys.pushAsked)
                        defaults.set(true, forKey: Keys.pushAskedAtDrop)
                    }
                    model.proof = "fake-proof"
                    let joining = Task { try? await model.createAccount(name: "Robin", handle: "robinflush") }
                    // Joining waits for your pals, so with answers held it goes on to the app as soon as they've been asked for.
                    if config.holdAnswers { await fake.untilReadHeld() } else { await joining.value }
                    if config.seedInvites {
                        model.step = .duo
                        for (code, name) in ["invitekim": "Kim", "invitesam": "Sam", "invitenoa": "Noa"] { model.invited[code] = Invitee(name: name, contact: "+15550100") }
                    }
                    if config.skipOnboarding {
                        model.poopingOffer = nil
                        model.finishOnboarding()
                    }
                    // As if they'd joined before PostHog got any totals.
                    if UserDefaults.standard.bool(forKey: "PoopalzUntold") { model.telemetry.forgetTold() }
                    if pretendPings == .broken { await model.noteRegistered(false) }
                }
            }
            if let tab = config.tab.flatMap(Tab.init(rawValue:)) { model.tab = tab }
            return model
        }
        let tokens = KeychainTokenStore()
        let proof = AppProof(base: config.apiBase)
        let api = HTTPPoopalzService(base: config.apiBase, tokens: tokens, prover: proof)
        let file = (try? GutLogFile.standard()) ?? GutLogFile(url: FileManager.default.temporaryDirectory.appendingPathComponent("gut-log.json"))
        let model = AppModel(api: api, tokens: tokens, logFile: file, defaults: .standard, logKeys: KeychainLogKeyStore(), ideaBoards: .service(config.ideasBoard ?? "poopalz", at: config.ideasBase))
        model.noteAPI(config.apiBase)
        model.realApp = RealApp(proof)
        if config.reset { model.wipeLocal() }
        model.watchNetwork()
        model.sendAsleep(with: api)
        if let tab = config.tab.flatMap(Tab.init(rawValue:)) { model.tab = tab }
        return model
    }

    // MARK: Account

    /// Signs in. An account already on this phone from before sign-in is kept, pals and all.
    func signIn(_ signIn: SignIn, name: String? = nil) async throws {
        let result = try await api.signIn(signIn)
        stepError = nil
        unansweredHandles = []
        switch result {
        case .signedIn(let account):
            // The server folds an account from before sign-in into the one you sign in to, so what it had waiting goes along.
            if let old = self.account, !isSignedIn, old.id != account.id { moveWaiting(from: old.id, to: account.id) }
            session += 1
            setAccount(account)
            // Signing out stopped any backup that was going, even if it's the same person back.
            backUpLog()
            setName(account.name)
            offline = false
            if pushAsked { finishOnboarding() } else { step = .notifications }
            await acceptInvite()
            await refreshPals()
            // Not kept waiting for: signing in shouldn't look slower because of a drop from before.
            Task { await flushOutbox(force: true) }
        case .isNew(let proof, let foundBy):
            // Whoever this phone remembers, it isn't them.
            tokens.setToken(nil)
            forgetAccount()
            (self.proof, self.foundBy) = (proof, foundBy)
            appleName = name?.split(separator: " ").first.map(String.init) ?? ""
            step = .profile
        }
    }

    /// Texts or emails a code that works only on this phone, because only this phone has the secret it's used with.
    func sendSignInCode(to address: String) async throws {
        let secret = defaults.string(forKey: Keys.linkSecret) ?? AccountAppleNonce.random()
        defaults.set(secret, forKey: Keys.linkSecret)
        stepError = nil
        try await api.sendSignInCode(to: address, challenge: AccountAppleNonce.sha256(secret))
    }

    func signIn(code: String) async throws {
        try await signIn(.code(code, verifier: defaults.string(forKey: Keys.linkSecret) ?? ""))
        defaults.removeObject(forKey: Keys.linkSecret)
    }

    private func openSignInLink(_ link: String) async {
        guard !isSignedIn else { return }
        // Tapping a used link again mustn't take you out of picking your name.
        if proof == nil { step = .signIn }
        do {
            try await signIn(.link(link, verifier: defaults.string(forKey: Keys.linkSecret) ?? ""))
            defaults.removeObject(forKey: Keys.linkSecret)
        } catch { stepError = error.localizedDescription }
    }

    /// Makes your account once you've signed in, then adds the pal whose invite brought you here.
    func createAccount(name: String, handle: String, findable: Bool = true) async throws {
        guard let proof else { step = .signIn; return }
        unansweredHandles.insert(handle)
        do {
            let created = try await api.createAccount(name: name, handle: handle, proof: proof, findable: findable)
            var saved = created
            saved.token = nil
            session += 1
            setAccount(saved)
            // The account can be made and this not. Then it's asked for until it's on, as the switch said it is.
            if findable, saved.findable == false { findableToSend = true }
            poopingOffer = hasReadyMade ? .new : nil
        } catch let error as PoopalzServiceError where error.isProofExpired {
            self.proof = nil
            stepError = error.localizedDescription
            step = .signIn
            throw error
        } catch let error as PoopalzServiceError where error.isAboutHandle {
            unansweredHandles.remove(handle)
            throw error
        }
        self.proof = nil
        setName(name)
        offline = false
        telemetry.wasTold()
        telemetry.count(.signupDone)
        await acceptInvite()
        await refreshPals()
        Task { await flushOutbox(force: true) }
        // Usually known before first run ends, so its last page is there at once. iOS can take minutes over it on a new phone, so
        // nobody waits for it here.
        Task { _ = await learnPings() }
        step = .duo
        Task { await resumeInvite() }
    }

    /// Whether a handle is free, or nil when that can't be said and saving has to ask. The server can't know who's asking here,
    /// so one that's yours is "taken" too, and the phone may not have heard yet that it's yours.
    func checkHandle(_ handle: String) async -> HandleCheck? {
        guard let answer = try? await api.checkHandle(handle) else { return nil }
        guard !answer.available else { return answer }
        guard account != nil else { return unansweredHandles.contains(handle) ? nil : answer }
        guard let me = try? await api.me() else { return nil }
        _ = refresh(me)
        return me.handle == handle ? nil : answer
    }

    /// Someone who came from an invite said yes by joining. If it can't be added yet, Pals asks again later.
    /// False when no answer came, so it's worth another try.
    @discardableResult private func acceptInvite() async -> Bool {
        guard let code = pendingInvite else { return true }
        do {
            _ = try await addPal(code: code)
            // Another link may have come while it was asking.
            if pendingInvite == code { (pendingInvite, stepError) = (nil, nil) }
        } catch PoopalzServiceError.unreachable {
            if pendingInvite == code { stepError = PoopalzServiceError.unreachable.localizedDescription }
            return false
        } catch let error as PoopalzServiceError where error.isUnknownInvite {
            // If you've moved on while it was asking, the note waits on My Pals. Turning the page would close what you've opened.
            inviteDied(code)
        } catch {
            stepError = error.localizedDescription
            if Outbox.disposition(for: error) == .drop, pendingInvite == code { pendingInvite = nil }
        }
        return true
    }

    func finishOnboarding() {
        defaults.set(true, forKey: Keys.onboarded)
        isOnboarded = true
        // The duo page has just said so.
        if step == .duo { justJoined = nil }
        settlePoopingOffer()
        limitPoopingCheck()
        if pushAsk != nil { pushAsk = .pals }
        opened()
        // One that couldn't be added in first run is asked about again, so a dead one isn't offered.
        if pendingInvite != nil, inviter == nil {
            askWhoInvited()
            Task { await resumeInvite() }
        }
        Task { await registerForPushIfAllowed() }
        // So pals can show you theirs, and whatever you took back while signed out goes.
        Task { await syncBowl() }
    }

    /// Signs this phone out. Your account, pals and the private log stay.
    func signOut() async {
        try? await api.signOut(apnsToken: apnsToken)
        realApp?.startOver()
        UIApplication.shared.unregisterForRemoteNotifications()
        forgetAccount()
        // Whoever signs in next didn't tap it. Signing up forgets an account too, and there it's still you who did.
        closeDeadInvite()
        tokens.setToken(nil)
        // What iOS holds could still go as you.
        await iPhoneSends?.settled()
    }

    private func forgetAccount() {
        setAccount(nil)
        isOnboarded = false
        defaults.removeObject(forKey: Keys.onboarded)
        defaults.removeObject(forKey: Keys.sawReactions)
        defaults.removeObject(forKey: Keys.sawStreaks)
        defaults.removeObject(forKey: Keys.ownWords)
        defaults.removeObject(forKey: Keys.lastLines)
        lastLines = [:]
        defaults.removeObject(forKey: Keys.pals)
        knowsPals = false
        (pals, requests, suggestions, waiting, asked, joinedIDs, justJoined) = ([], [], [], [], [], [], nil)
        feed = []
        feedLoaded = false
        leaveVisit()
        (landed, tappedDrop, joinedIn, pushAsk, pings, dropDown, registered) = (nil, nil, [], nil, nil, nil, nil)
        defaults.removeObject(forKey: Keys.ranPooping)
        poopingLines.startOver()
        telemetry.forgetTold()
        poopingOffer = nil
        LogDocuments.forget()
        pictures.forget()
        step = .signIn
        tab = .wheel
    }

    private func setName(_ name: String) {
        displayName = name
        defaults.set(name, forKey: Keys.name)
    }

    private func setAccount(_ account: Account?) {
        let someoneElse = account?.id != self.account?.id
        let otherIdeas = someoneElse || account?.ideasCode != self.account?.ideasCode || isSignedIn != (account?.signIns?.isEmpty == false)
        self.account = account
        if otherIdeas { openIdeas() }
        // The code that says which ideas are yours stays out of the file, and out of the phone's backup.
        var saved = account
        saved?.ideasCode = nil
        if let saved, let data = try? JSONEncoder.poopalz.encode(saved) {
            defaults.set(data, forKey: Keys.account)
        } else {
            defaults.removeObject(forKey: Keys.account)
        }
        if someoneElse {
            loadWaiting()
            scheduleRetry()
        }
        // It's on, from here or another phone, so there's nothing left to ask for.
        if findableToSend == true, account?.findable == true { findableToSend = nil }
        claimLog()
    }

    /// Takes a change to the account you're in. An answer that comes after someone else signed in isn't theirs.
    @discardableResult private func refresh(_ updated: Account) -> Bool {
        guard updated.id == account?.id else { return false }
        setAccount(updated)
        return true
    }

    /// Whose a new drop is. While signed out that's the last person here, as the private log is theirs too.
    private var owner: String? { account?.id ?? logID }

    /// Invite names and unsent drops are kept apart for each account, so they're here when it signs back in and nobody
    /// else sees or sends them. Nothing is loaded while signed out.
    private func loadWaiting() {
        retry?.cancel()
        if let owner {
            // From before anyone signed in, or from a build that kept one set for the whole phone.
            let loose = outboxFile.load()
            if loose.isEmpty || (try? addToOutbox(loose.items, of: owner)) != nil { try? outboxFile.delete() }
            if let data = defaults.data(forKey: Keys.invited) {
                defaults.set(data, forKey: invitedKey(owner))
                defaults.removeObject(forKey: Keys.invited)
            }
        }
        invited = [:]
        queue = account.map { outboxFile.shelf(for: $0.id).load() } ?? Outbox()
        tooOld = account.map { defaults.integer(forKey: "\(Keys.tooOld).\($0.id)") } ?? 0
        findableToSend = account.flatMap { defaults.object(forKey: findableToSendKey($0.id)) as? Bool }
        guard let id = account?.id else { return }
        invited = savedInvited(of: id)
    }

    private func invitedKey(_ id: String) -> String { "\(Keys.invited).\(id)" }

    private func savedInvited(of id: String) -> [String: Invitee] {
        defaults.data(forKey: invitedKey(id)).flatMap { try? JSONDecoder.poopalz.decode([String: Invitee].self, from: $0) } ?? [:]
    }

    private func moveWaiting(from old: String, to new: String) {
        movedTo[old] = new
        // The next one still waits for one that's on its way.
        firstTries[new] = firstTries[new] ?? firstTries[old]
        guard (try? addToOutbox(outboxFile.shelf(for: old).load().items, of: new)) != nil else { return }
        for (id, person) in savedInvited(of: old) { changeInvited(of: new) { $0[id] = person } }
        forgetWaiting(of: old)
    }

    /// Accounts from before sign-in that became one their owner already had, since the app opened.
    @ObservationIgnored private var movedTo: [String: String] = [:]

    /// Whether whoever sent something is the one signed in now, even if their account has moved since.
    private func isHere(_ sender: String?) -> Bool {
        guard let id = account?.id, let sender else { return false }
        return id == movedTo[sender] ?? sender
    }

    private func forgetWaiting(of id: String) {
        try? outboxFile.shelf(for: id).delete()
        defaults.removeObject(forKey: invitedKey(id))
        defaults.removeObject(forKey: "\(Keys.tooOld).\(id)")
    }

    /// Remembers when a developer has run this install on an API of their own. That one and the real one don't know each
    /// other's accounts, so from then on neither's "no" is proof enough to erase a log that can't be brought back.
    func noteAPI(_ base: URL) {
        if base != AppConfig.defaultAPIBase { defaults.set(true, forKey: Keys.usedAnotherAPI) }
    }

    /// Erases what's kept here for accounts deleted on another phone: the private log, invite names and unsent drops. A 401
    /// can't tell those from a sign-out, so this asks, and only a clear no counts. The server also deletes an account from
    /// before sign-in once it's folded into another, but such an account never owns a log.
    func forgetDeletedAccounts() async {
        guard !defaults.bool(forKey: Keys.usedAnotherAPI) else { return }
        let names = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(invitedKey("")) }.map { String($0.dropFirst(invitedKey("").count)) }
        let owners = [defaults.string(forKey: Keys.logOwner), defaults.string(forKey: Keys.looseOwner), logID].compactMap(\.self)
        let logs = (try? logFile.shelved()) ?? []
        for id in Set(names + outboxFile.shelved + logs + backup.remembered + owners) where id != account?.id {
            guard (try? await api.accountExists(id: id)) == false, id != account?.id else { continue }
            // Builds up to 1.0 left an export behind on signing out.
            if logID == id { LogDocuments.forget() }
            await forgetKept(for: id).value
        }
    }

    /// Erases everything kept under a deleted account's id. It's out of sight at once, and the files are gone when this has ended.
    @discardableResult private func forgetKept(for id: String) -> Task<Void, Never> {
        deleted.insert(id)
        backup.forget(accountID: id)
        bowl.forget(accountID: id)
        rememberingWhere[id] = nil
        defaults.removeObject(forKey: toShowKey(id))
        defaults.removeObject(forKey: toDeleteKey(id))
        defaults.removeObject(forKey: findableToSendKey(id))
        defaults.removeObject(forKey: toMoveKey(id))
        defaults.removeObject(forKey: zonesKey(id))
        forgetWaiting(of: id)
        return eraseLog(of: id)
    }

    /// Everybody gets their own board, so a half-written idea never shows to whoever signs in next.
    private func openIdeas() {
        guard isSignedIn, let ideaBoards, let id = account?.id, let code = account?.ideasCode else { return ideas = nil }
        ideas = Ideas(words: IdeaBoards.words, store: ideaBoards.store(code).openingWhereItCan().asking { [weak self] in try await self?.stillHere(id) }) { [weak self] spot in
            if let place = IdeaPlace(rawValue: spot) { self?.show(place) }
        }
    }

    /// Takes you to a finished idea. You pressed "Show me", the row that says it's in, or its ping.
    private func show(_ place: IdeaPlace) {
        switch place {
        case .wheel: openWheel()
        }
    }

    /// Whether there's something to say under the thing at `place`: that it was your idea, or once that it's new.
    func hasIdea(at place: IdeaPlace) -> Bool { ideas?.landing?.spot == place.rawValue || ideas?.page?.new?.spot == place.rawValue }

    /// How many places say "Your idea". Folding puts the new page up before the old one goes, and that isn't leaving.
    @ObservationIgnored private var captions = 0
    func captionAppeared() { captions += 1 }
    func captionDisappeared(from place: IdeaPlace) {
        captions -= 1
        let ideas = ideas
        Task {
            try? await Task.sleep(for: .seconds(1))
            if captions == 0 { ideas?.left(place.rawValue) }
        }
    }

    /// The idea board can't know an account is gone, so another phone of yours could still put something up that nobody would
    /// ever take down. Our server knows, so it's asked first.
    private func stillHere(_ id: String) async throws {
        let session = session
        do {
            guard try await api.me().id == id, account?.id == id else { throw URLError(.userAuthenticationRequired) }
        } catch {
            noteFailure(error, for: id, in: session)
            throw error
        }
    }

    /// The code isn't kept on the phone, so it's asked for as the app opens.
    func findIdeas() async {
        guard isSignedIn, let id = account?.id, account?.ideasCode == nil else { return }
        let session = session
        do {
            let me = try await api.me()
            if account?.id == id, self.session == session { refresh(me) }
        } catch { noteFailure(error, for: id, in: session) }
    }

    private func eraseLog(of id: String?) -> Task<Void, Never> {
        let isTidy = tidyLoose()
        // For nobody, that's both of the files they could have used, unless someone has them.
        let all = [defaults.string(forKey: Keys.logOwner) == id ? logFile : nil, id.map(logFile.shelf),
                   defaults.string(forKey: Keys.looseOwner) == id ? logFile.loose : nil].compactMap(\.self)
        // One that says what in the loose log is theirs stays until that can be read. `forgetDeletedAccounts` tries again.
        let files = isTidy ? all : all.filter { $0.url != logFile.loose.url && $0.isReadable && logFile.loose.isReadable }
        let theirs = files.map(saver(of:))
        for one in theirs {
            // Tried before, and what's in it now was logged since.
            if one.erasing, one.file.url == logFile.loose.url {
                one.retry()
                continue
            }
            privatePictures.delete(one.log.entries.map(\.id))
            erase(one)
        }
        // What was logged for them behind someone else's file goes too, so whatever comes next is the next person's.
        if let id, looseNext == id {
            looseNext = nil
            let loose = saver(of: logFile.loose)
            privatePictures.delete(loose.log.entries.map(\.id))
            loose.erase()
        }
        if logID == id {
            logID = nil
            use(file(of: nil))
        }
        return Task {
            var gone = files.count == all.count
            for one in theirs where await !one.saved() { gone = false }
            // What can't be deleted keeps its owner, so it's tried again later and never becomes the next person's.
            guard gone, let id, logID != id, defaults.string(forKey: Keys.logOwner) == id else { return }
            defaults.removeObject(forKey: Keys.logOwner)
        }
    }

    /// Changes who someone has invited, whether or not they're still the one signed in.
    private func changeInvited(of owner: String?, _ change: (inout [String: Invitee]) -> Void) {
        guard let owner, !deleted.contains(owner) else { return }
        var all = owner == account?.id ? invited : savedInvited(of: owner)
        change(&all)
        if owner == account?.id { invited = all }
        if let data = try? JSONEncoder.poopalz.encode(all) { defaults.set(data, forKey: invitedKey(owner)) }
    }

    /// Accounts deleted since the app opened. An answer that comes later must not write their files again.
    private var deleted: Set<String> = []

    /// Adds drops to the saved outbox of someone who may not be signed in, or to the one nobody owns yet.
    private func addToOutbox(_ drops: [OutboxDrop], of owner: String?) throws {
        let file = owner.map(outboxFile.shelf) ?? outboxFile
        var saved = file.load()
        for drop in drops { saved.add(drop) }
        try file.save(saved)
    }

    /// Where someone's log is saved. The main file is for whoever signed in first, and everyone else has a shelf. Neither
    /// ever moves when someone else signs in, so a full phone can't leave one person's log in another's hands.
    private func file(of id: String?) -> GutLogFile {
        let owner = defaults.string(forKey: Keys.logOwner)
        if let id { return id == owner ? logFile : logFile.shelf(for: id) }
        // Nobody's stays in the loose one if it began there, even once the main file has no owner.
        return owner == nil && (logFile.exists || !logFile.loose.exists) ? logFile : logFile.loose
    }

    /// The one that saves this file. There's never a second.
    private func saver(of file: GutLogFile) -> SavedLog {
        if let open = savers[file.url] { return open }
        let new = SavedLog(file, beforeFile: beforeLogFile) { [weak self] in self?.heard(from: $0) }
        savers[file.url] = new
        return new
    }

    /// Once the loose log is gone, the next one is nobody's yet.
    private func erase(_ one: SavedLog) {
        guard one.file.url == logFile.loose.url else { return one.erase() }
        one.erase { [weak self] in
            guard let self else { return }
            defaults.set(looseNext, forKey: Keys.looseOwner)
            showLog()
            guard looseNext != nil else { return }
            looseNext = nil
            Task { self.claimLog() }
        }
    }

    /// Who gets what was logged by nobody in particular while the loose log's old file still had to be deleted.
    @ObservationIgnored private var looseNext: String?

    private func heard(from one: SavedLog) {
        if one === saver { showLog() }
        // Its save may have been all that was in the way.
        if !looseIsKnown, one.file.url == logFile.loose.url, !one.busy, !one.failed { Task { claimLog() } }
        if isSaving {
            savingTime = savingTime ?? ExtraTime()
        } else {
            savingTime?.end()
            savingTime = nil
        }
        letGo(of: one)
    }

    /// Nobody else's log stays open once there's nothing left to do for it.
    private func letGo(of one: SavedLog) {
        if one !== saver, !one.busy, !one.failed { savers[one.file.url] = nil }
    }

    /// Only what's new, as every screen that shows the log is drawn again for it.
    private func showLog() {
        // Nobody is here, and the loose log is already someone's, or may be.
        let isLoose = saver.file.url == logFile.loose.url
        let hidden = isLoose && (!looseIsKnown || logID == nil && (looseNext ?? defaults.string(forKey: Keys.looseOwner)) != nil)
        var new = hidden ? GutLog() : saver.log
        // Some of it may be waiting to go back in someone's.
        if isLoose, !new.entries.isEmpty { new.leaveOut(looseHad) }
        if log != new { log = new }
        if logUnsaved != saver.failed { logUnsaved = saver.failed }
    }

    /// Opens the log in `file`. The one that was open is still saved, in its own file.
    private func use(_ file: GutLogFile) {
        let before = saver
        saver = saver(of: file)
        showLog()
        if let before { letGo(of: before) }
    }

    /// Opens the log of whoever has signed in. One from before anyone had signed in goes to the first who does.
    private func claimLog() {
        guard let id = account?.id, isSignedIn else {
            tidyLoose()
            return
        }
        let isNew = logID != id
        let isTidy = tidyLoose()
        if logID == nil {
            if defaults.string(forKey: Keys.logOwner) == nil { defaults.set(id, forKey: Keys.logOwner) }
            // Said before anything moves, so if the app closes halfway the rest still goes to them, and to nobody else.
            let isErasing = savers[logFile.loose.url]?.erasing == true
            let isEmptied = isErasing && savers[logFile.loose.url]?.log == GutLog()
            if isHere(logFile.loose), !isEmptied {
                if isErasing {
                    looseNext = looseNext ?? id
                } else if defaults.string(forKey: Keys.looseOwner) == nil {
                    defaults.set(id, forKey: Keys.looseOwner)
                }
            }
        }
        logID = id
        let own = file(of: id)
        if isNew { use(own) }
        // Builds up to 27 could leave a log on its shelf and call the main file its owner's.
        // While its old file is being deleted, all that's in the loose log is what was logged since.
        let looseIsFor = savers[logFile.loose.url]?.erasing == true ? looseNext : defaults.string(forKey: Keys.looseOwner)
        let others = [logFile.shelf(for: id), isTidy && looseIsFor == id ? logFile.loose : nil].compactMap(\.self)
        for file in others where file.url != own.url && isHere(file) { fold(file, into: saver) }
        if isNew { backUpLog() }
    }

    /// Whether every log that could say whose the loose one is has been read.
    @ObservationIgnored private var looseIsKnown = true

    /// Takes out of the loose log whatever someone other than its owner has in theirs, and whatever anyone deleted. Older builds could
    /// fail to delete the file once it was in someone's, and the next person got it too. False while that can't be done: a log
    /// can't be read, as before the phone's first unlock, or something still has to be saved in theirs. Until then nobody
    /// gets any of it.
    @discardableResult private func tidyLoose() -> Bool {
        looseIsKnown = true
        guard isHere(logFile.loose) else { return true }
        var loose = saver(of: logFile.loose)
        defer {
            if saver === loose { showLog() }
            letGo(of: loose)
        }
        if loose.unread {
            let couldRead = logFile.loose.isReadable
            // A damaged one is no use to anybody, and goes with its owner.
            guard (try? logFile.loose.load()) != nil else {
                looseIsKnown = couldRead
                return couldRead
            }
            // It can be read now. Something logged meanwhile has to go in with it first.
            guard !loose.busy, !loose.failed else {
                looseIsKnown = false
                loose.retry()
                return false
            }
            let before = loose
            savers[logFile.loose.url] = nil
            loose = saver(of: logFile.loose)
            if saver === before { saver = loose }
        }
        let ids = loose.log.ids
        let (main, owner) = (defaults.string(forKey: Keys.logOwner), defaults.string(forKey: Keys.looseOwner))
        var had = ids.intersection(looseHad)
        var unsaved: Set<String> = []
        let shelved = try? logFile.shelved()
        var isKnown = shelved != nil
        let others = Set((shelved ?? []) + [main].compactMap(\.self)).subtracting([owner].compactMap(\.self))
        // Its owner last, once it's known what is someone else's.
        for id in Array(others) + [owner].compactMap(\.self) {
            let files = [logFile.shelf(for: id), id == main ? logFile : nil].compactMap(\.self)
            let found = files.compactMap { try? $0.mentions(of: ids) }
            // Deleted from one of theirs is deleted from them all.
            let deleted = found.reduce(into: Set<String>()) { $0.formUnion($1.deleted) }
            var live = found.reduce(into: Set<String>()) { $0.formUnion($1.all) }.subtracting(deleted)
            had.formUnion(deleted)
            // The rest of its owner's is about to go in theirs anyway.
            if id != owner { had.formUnion(live) }
            // What one of them says still counts, as that one may be gone by the time the other can be read.
            guard found.count == files.count else { isKnown = false; continue }
            live.formIntersection(had)
            guard !live.isEmpty else { continue }
            // A damaged log had them. These may be the last copies, so they stay here until they're safely back in theirs.
            let lost = files.reduce(into: live) { $0.subtract((try? $1.load())?.ids ?? []) }
            let own = saver(of: file(of: id))
            if !own.erasing, !lost.isEmpty {
                unsaved.formUnion(lost)
                if !lost.isSubset(of: own.log.ids) { giveBack(lost, of: loose.log, to: own) }
            }
            letGo(of: own)
        }
        looseIsKnown = isKnown
        looseHad.formUnion(had)
        guard isKnown else { return false }
        let done = had.subtracting(unsaved)
        if done.isEmpty { return unsaved.isEmpty }
        if done != ids {
            loose.change { $0.leaveOut(done) }
        } else {
            erase(loose)
        }
        return unsaved.isEmpty
    }

    private func giveBack(_ ids: Set<String>, of loose: GutLog, to own: SavedLog) {
        var back = loose
        back.leaveOut(loose.ids.subtracting(ids))
        own.change { [back] in $0 = GutLog.merging(phone: $0, server: back) }
        Task {
            guard await own.saved() else { return }
            claimLog()
        }
    }

    /// Every id known to be someone's while the loose log's file had it. Kept because the file may outlive the log that showed
    /// whose it was.
    private var looseHad: Set<String> {
        get { Set(defaults.stringArray(forKey: Keys.looseHad) ?? []) }
        set { if newValue != looseHad { defaults.set(Array(newValue), forKey: Keys.looseHad) } }
    }

    /// Whether there's a file, or something that couldn't be saved to it yet.
    private func isHere(_ file: GutLogFile) -> Bool {
        if let open = savers[file.url], open.busy || open.failed { return true }
        return file.exists
    }

    /// Adds what's in another file of theirs to their log. The file goes only once all it held is safely in `mine`, and one
    /// that can't be read yet waits for the next time.
    private func fold(_ file: GutLogFile, into mine: SavedLog) {
        let other = saver(of: file)
        let (found, readable) = (other.log, !other.unread)
        letGo(of: other)
        guard readable else { return }
        if GutLog.merging(phone: mine.log, server: found) != mine.log { mine.change { $0 = GutLog.merging(phone: $0, server: found) } }
        Task {
            guard await mine.saved() else { return }
            let other = saver(of: file)
            guard !other.unread, other.log == found else { return letGo(of: other) }
            // They have all of it now, so what's logged from here on may be someone else's.
            if other.erasing, other.file.url == logFile.loose.url { looseNext = nil }
            erase(other)
        }
    }

    /// Waits until the log is in its file, or couldn't be. Then `logUnsaved` says which.
    func logSaved() async { await saver.saved() }

    func updateProfile(name: String, handle: String) async throws {
        let updated = try await api.updateMe(name: name, handle: handle)
        if refresh(updated) { setName(updated.name) }
    }

    /// Deletes your account on the server and everything on this phone.
    func deleteAccount() async throws {
        let id = account?.id
        if id != nil {
            do {
                try await api.deleteMe()
            } catch let error as PoopalzServiceError where error.isUnauthorized {
                // Already gone on the server.
            }
        }
        // If someone else has signed in meanwhile, the rest of this phone is theirs, even once they've signed out again.
        let isStillTheirs = account?.id == id || account == nil && logID == id
        let erasing = [isStillTheirs ? wipeLocal() : nil, id.map { forgetKept(for: $0) }]
        for files in erasing { await files?.value }
    }

    /// Deletes every entry in the private log, here and on your other phones.
    func deleteLog() {
        privatePictures.delete(log.entries.map(\.id))
        showAgain(log.entries.filter { $0.shown?.isEmpty == false }.compactMap(\.dropID))
        let now = now()
        changeLog { $0.removeAll(now: now) }
    }

    /// Deletes one poo from your log, on all your phones, and from your pals' feeds if they were told.
    func deletePoo(_ id: UUID) {
        guard let entry = log.entries.first(where: { $0.id == id }) else { return }
        privatePictures.delete([id])
        neverGot[id] = nil
        let now = now()
        changeLog { $0.remove(id, now: now) }
        // Its details go from the server with it.
        for drop in entry.drops { toShow.remove(drop) }
        deleteDrops(entry.drops + stopSending([id]))
    }

    /// The same, for one picked in the feed. It leaves everybody's feed even when it isn't in your log.
    func deletePoo(drop: String) {
        if let entry = logEntry(ofDrop: drop) { return deletePoo(entry.id) }
        toShow.remove(drop)
        deleteDrops([drop])
    }

    func logEntry(ofDrop id: String) -> GutLogEntry? { log.entries.first { $0.drops.contains(id) } }

    /// Takes what's still to be sent about these out of the outbox. Returns the keys, as a try may have got there unheard.
    private func stopSending(_ entries: Set<UUID>) -> [String] {
        unsendable.formUnion(entries)
        for entry in entries { stopWaiting(entry, .loggedOnly(Self.deletedWords)) }
        var keys: [String] = []
        changeOutbox(of: owner) { box in
            for item in box.items where item.logEntry.map(entries.contains) == true {
                keys.append(item.id)
                box.remove(item.id)
            }
        }
        return keys
    }

    /// Deleted from the log since the app opened, so an answer that comes back about one doesn't put it in the feed.
    @ObservationIgnored private var unsendable: Set<UUID> = []
    /// Drops deleted since the app opened. A feed that was on its way may still have them.
    @ObservationIgnored private var gone: Set<String> = []

    /// Drops the server hasn't heard are deleted, kept until it has.
    private var toDelete: Set<String> {
        get { Set(defaults.stringArray(forKey: toDeleteKey(owner)) ?? []) }
        set { defaults.set(newValue.isEmpty ? nil : Array(newValue), forKey: toDeleteKey(owner)) }
    }
    private func toDeleteKey(_ owner: String?) -> String { "\(Keys.toDelete).\(owner ?? "")" }

    private func deleteDrops(_ keys: some Collection<String>) {
        guard !keys.isEmpty else { return }
        gone.formUnion(keys)
        toDelete.formUnion(keys)
        feed.removeAll { gone.contains($0.id) }
        Task { await sendDeletes() }
    }

    /// Without the ones you've deleted, whether or not the server knows yet.
    private func withoutDeleted(_ items: [FeedItem]) -> [FeedItem] {
        let deleted = gone.union(toDelete)
        return deleted.isEmpty ? items : items.filter { !deleted.contains($0.id) }
    }

    private func sendDeletes() async {
        guard let id = account?.id else { return }
        let session = session
        for key in toDelete {
            do {
                try await api.deleteDrop(key: key)
            } catch {
                guard account?.id == id, self.session == session else { return }
                noteFailure(error, for: id, in: session)
                // It's kept, and tried again when the app opens or the network comes back.
                if Outbox.disposition(for: error) == .retry { return }
            }
            guard account?.id == id, self.session == session else { return }
            toDelete.remove(key)
        }
    }

    // MARK: When it was

    /// Logs one you'd forgotten, at the time it was. Your pals see it in The Toilet, and nobody is pinged.
    func addEarlier(_ type: PooType, at: Date, showing audience: Audience) {
        let entry = GutLogEntry(type: type, at: min(at, now()))
        changeLog { $0.add(entry) }
        guard audience != .pals([]) else { return }
        changeOutbox(of: owner) { $0.add(OutboxDrop(type: type, audience: audience, at: entry.at, logEntry: entry.id, earlier: true)) }
        Task { await flushOutbox(force: true) }
    }

    /// Changes when one was, on all your phones and in your pals' feeds. Nobody is pinged.
    func changeTime(of id: UUID, to at: Date) {
        guard let before = log.entries.first(where: { $0.id == id })?.at else { return }
        let now = now(), time = min(at, now)
        changeLog { $0.move(id, to: time, now: now) }
        guard let entry = log.entries.first(where: { $0.id == id }), entry.at != before else { return }
        changeOutbox(of: owner) { $0.move(id, to: entry.at) }
        toMove.insert(id.uuidString)
        for index in feed.indices where entry.drops.contains(feed[index].id) { feed[index].at = entry.at }
        feed.sort { $0.at > $1.at }
        Task { await sendMoves() }
    }

    /// The entries whose drops the server may have at another time than the saved log, by id, kept until they agree.
    private var toMove: Set<String> {
        get { Set(defaults.stringArray(forKey: toMoveKey(owner)) ?? []) }
        set { defaults.set(newValue.isEmpty ? nil : Array(newValue), forKey: toMoveKey(owner)) }
    }
    private func toMoveKey(_ owner: String?) -> String { "\(Keys.toMove).\(owner ?? "")" }
    /// One at a time, so an older time never lands on a newer one.
    @ObservationIgnored private var isMoving = false
    /// Asked again while one was at it, such as when a drop got there meanwhile.
    @ObservationIgnored private var movesAgain = false

    private func sendMoves() async {
        guard !isMoving else { return movesAgain = true }
        guard !toMove.isEmpty, let id = account?.id else { return }
        let session = session
        (isMoving, movesAgain) = (true, false)
        defer {
            isMoving = false
            if movesAgain { Task { await sendMoves() } }
        }
        var stillToGo: Set<String> = []
        while let key = toMove.subtracting(stillToGo).first {
            let entry = { self.log.entries.first { $0.id.uuidString == key } }
            guard let sent = entry() else { toMove.remove(key); continue }
            for drop in sent.drops {
                do {
                    try await api.moveDrop(id: drop, to: sent.at)
                } catch {
                    guard account?.id == id, self.session == session else { return }
                    noteFailure(error, for: id, in: session)
                    // It's kept, and tried again when the app opens or the network comes back. A drop that's gone needs nothing.
                    if Outbox.disposition(for: error) == .retry { return }
                }
                guard account?.id == id, self.session == session else { return }
            }
            // Kept until the log has it too. If it never does, the old time goes back to the server.
            await logSaved()
            guard account?.id == id, self.session == session, !logUnsaved else { return }
            // Changed again meanwhile, or it went with the old time.
            guard let latest = entry(), latest.at == sent.at, latest.drops == sent.drops else { continue }
            // One that hasn't gone yet may be on its way with the old time.
            if queue.items.contains(where: { $0.logEntry?.uuidString == key }) { stillToGo.insert(key) } else { toMove.remove(key) }
        }
    }

    /// Everything is out of sight at once, and the log's file is gone when this has ended.
    @discardableResult func wipeLocal() -> Task<Void, Never> {
        realApp?.startOver()
        forgetAccount()
        tokens.setToken(nil)
        displayName = nil
        (pendingInvite, inviter, inviteIsDead) = (nil, nil, false)
        defaults.removeObject(forKey: Keys.name)
        defaults.removeObject(forKey: Keys.pushAsked)
        defaults.removeObject(forKey: Keys.pushAskedAtDrop)
        defaults.removeObject(forKey: Keys.askedPooping)
        try? outboxFile.delete()
        step = .hello
        return eraseLog(of: logID)
    }

    // MARK: Drops

    enum DropOutcome: Equatable {
        /// Sent; the API says how many pals it reached.
        case sent(recipients: Int?)
        /// Logged privately and waiting in the outbox to tell your pals.
        case queued
        /// Logged privately, but the API refused to share it (say, a pal was removed).
        case loggedOnly(String)
    }

    static let unsavedWords = "Your phone couldn't save your log. Free up some space before you close Poopalz."
    static let queuedWords = "Will tell your pals when you're back online. Just don't swipe Poopalz away."
    /// From Siri, when Poopalz isn't open. iOS takes its time over what an app that isn't open asks it to send.
    static let queuedAsleepWords = "Logged. Your pals will hear sometime after you're back online. If you swipe Poopalz away, they'll hear once you open it again."
    static let tooOldWords = "It waited a day to send, so your pals weren't told. It's still in your log."
    /// Not that it won't be sent: it may just have been, though the app hadn't heard.
    static let deletedWords = "You deleted this one."
    static let signedOutWords = "Logged. Will tell your pals once you've signed in again."

    /// Every drop your pals haven't been told about yet, as it's saved. Holds the kind, who to tell and when; never
    /// health details.
    private var queue = Outbox() { didSet { if queue != oldValue { handOver?(queue.items) } } }
    /// Told what's waiting whenever that changes, for iOS to send if the app can't.
    @ObservationIgnored var handOver: (([OutboxDrop]) -> Void)?
    /// Sends what's waiting while the app is asleep. None in a fake run.
    @ObservationIgnored private(set) var iPhoneSends: IPhoneSends?
    /// Drops on their way for the first time. They're saved in case the app closes, but they aren't waiting.
    private var sending: Set<String> = []
    /// Those of them iOS has already got there.
    private var sentByIPhone: [String: Drop] = [:]
    /// Drops waiting to be sent.
    var outbox: Outbox { Outbox(items: queue.items.filter { !sending.contains($0.id) }) }
    /// How many of those your pals will be told about.
    var waitingToTell: Int { outbox.items.filter { $0.earlier != true }.count }
    /// Whose waiting drops are being sent. One person's slow send doesn't hold up the next one's. The task says whether the
    /// server could be reached.
    private var flushing: (owner: String, session: Int, run: Task<Bool, Never>)?
    /// Each person's newest first try. Their next one waits for it.
    @ObservationIgnored private var firstTries: [String: Task<(entry: UUID, outcome: DropOutcome, dropID: String?), Never>] = [:]
    private var retry: Task<Void, Never>?
    private var network: NetworkWatcher?

    /// Has iOS send what's waiting whenever the app can't.
    func sendAsleep(with api: HTTPPoopalzService) {
        let sends = IPhoneSends(request: api.request(sending:)) { [weak self] in await self?.iPhoneSent($0, answer: $1) }
        iPhoneSends = sends
        handOver = sends.keep
    }

    /// iOS is done with its copy of one. If the API took it, that's noted now, as asking again might not get through.
    func iPhoneSent(_ label: String, answer: Data?) async {
        if let answer, let drop = HTTPPoopalzService.drop(in: answer), let item = queue.items.first(where: { IPhoneSends.label($0) == label }) {
            if sending.contains(item.id) { sentByIPhone[item.id] = drop }
            changeOutbox(of: account?.id) { $0.remove(item.id) }
            delivered(drop, logEntry: item.logEntry)
            offline = false
            stopWaiting(item, .sent(recipients: drop.recipientCount))
        }
        await flushOutbox(force: true)
    }

    /// The loos that say a poo of yours is waiting. A 🚨 and what it became can each have one.
    @ObservationIgnored private var stillSaysWaiting: [Waiting] = []

    /// How it ended for each that stopped waiting, for whatever comes up later to say so.
    @ObservationIgnored private var stopped: [UUID: DropOutcome] = [:]

    @MainActor private final class Waiting {
        let entry: UUID
        weak var room: PlayRoom?
        let words: (DropOutcome) -> String
        init(_ entry: UUID, in room: PlayRoom, words: @escaping (DropOutcome) -> String) { (self.entry, self.room, self.words) = (entry, room, words) }
    }

    private func sayWhenItStopsWaiting(_ result: (entry: UUID, outcome: DropOutcome, dropID: String?), in room: PlayRoom, _ words: @escaping (DropOutcome) -> String) {
        guard result.outcome == .queued else { return }
        saysItself(result.entry, in: room)
        stillSaysWaiting.append(Waiting(result.entry, in: room, words: words))
        if let outcome = stopped[result.entry] { stopWaiting(result.entry, outcome) }
    }

    /// This loo needn't hear about that one. Those that have closed needn't either.
    private func saysItself(_ entry: UUID, in room: PlayRoom) {
        stillSaysWaiting.removeAll { $0.room == nil || $0.room === room && $0.entry == entry }
    }

    private func stopWaiting(_ item: OutboxDrop, _ outcome: DropOutcome) {
        // How a 🚨 went says nothing of what it became meanwhile.
        if let entry = item.logEntry, !hasTurned(item) { stopWaiting(entry, outcome) }
    }

    private func stopWaiting(_ entry: UUID, _ outcome: DropOutcome) {
        stopped[entry] = outcome
        let waiting = stillSaysWaiting.filter { $0.entry == entry }
        guard !waiting.isEmpty, let mine = saver else { return }
        // The words say if the log couldn't be saved. By then a loo may have something newer to say.
        Task {
            await mine.saved()
            for one in waiting where stillSaysWaiting.contains(where: { $0 === one }) {
                stillSaysWaiting.removeAll { $0 === one }
                one.room?.stoppedWaiting(saying: one.words(outcome))
            }
        }
    }

    /// Asks iOS not to put the app to sleep halfway, when you lock the phone right after tapping.
    private func stayingAwake<T: Sendable>(_ work: @MainActor () async -> T) async -> T {
        let time = ExtraTime()
        defer { time.end() }
        return await work()
    }

    /// Watches for the network coming back, then sends the outbox and backs up the log.
    func watchNetwork() {
        network = NetworkWatcher { [weak self] in
            // Asleep, iOS has its own copy of anything waiting.
            guard self?.isInFront == true else { return }
            Task { await self?.flushOutbox(force: true) }
            Task { await self?.syncBowl() }
            Task { await self?.syncLog() }
        }
    }

    /// Logs the drop privately first, then tells your pals. If that can't happen now, it waits in the outbox.
    /// Returns once it's saved, with the log entry, so details can be added, and the drop's id once it's sent. `live` is the drop whose live
    /// screen it was sent from. If you've had one brewing 🚨, that one becomes this. `brewed` says which, from its screen.
    func drop(_ type: PooType, to audience: Audience, live: String? = nil, too: String? = nil, says: Says = Says(), brewed: String? = nil) async -> (entry: UUID, outcome: DropOutcome, dropID: String?) {
        await stayingAwake {
            let mine: SavedLog = saver
            let result = await log(type, andTell: audience, live: live, too: too, says: says, brewed: brewed)
            await mine.saved()
            // It may have gone, or been refused, while the log was being saved.
            guard let outcome = stopped[result.entry], result.outcome == .queued else { return result }
            guard case .sent = outcome else { return (result.entry, outcome, nil) }
            return (result.entry, outcome, log.entries.first { $0.id == result.entry }?.dropID)
        }
    }

    private func log(_ type: PooType, andTell audience: Audience, live: String?, too: String?, says: Says, brewed: String?) async -> (entry: UUID, outcome: DropOutcome, dropID: String?) {
        let isLanding = brewing(brewed) != nil && type != .warning
        var says = says
        let entry = logPrivately(type, brewed: brewed)
        if isLanding { earn(.calledIt) }
        if says.words != nil, audience != .pals([]) { earn(.poet) }
        if log.hasHadEveryKind { earn(.fullMenu) }
        if pals.contains(where: { ($0.streak ?? 0) >= 7 }) { earn(.regulars) }
        var queued = OutboxDrop(type: type, audience: audience, at: entry.at, logEntry: entry.id, too: live ?? too, says: says, brewed: isLanding ? entry.dropID : brewed)
        if !isLanding { telemetry.count(.dropLogged) }
        if type != .warning, audience != .pals([]) { poopingLines.went(at: entry.at) }
        let (owner, session) = (owner, session)
        // The 🚨 never went, or not that we've heard. While it's on its way for the first time only a 🚨 counts: what it became goes by its drop.
        let warning = isLanding ? savedOutbox(of: owner).items.first { $0.logEntry == entry.id && ($0.type == .warning || !sending.contains($0.id)) } : nil
        if warning == nil, audience == .pals([]), queued.brewed == nil { return (entry.id, .loggedOnly("Logged privately."), nil) }
        // Siri and "Me too!" pick none.
        if says.words == nil {
            let line = says.line ?? Says.any(for: type, after: lastLines[type.rawValue])
            says.line = line
            lastLines[type.rawValue] = line
            defaults.set(lastLines, forKey: Keys.lastLines)
        }
        queued.says = says
        let picked = queued
        if let warning {
            // One is saved, not two, or your pals would hear of both if the app closed now. The 🚨's key tells the API which it was.
            queued.id = warning.id
            if audience == .pals([]) {
                queued.audience = warning.audience
                // A line of ours was about the 🚨. Your own words still hold.
                if says.words == nil, let before = warning.says, before.words != nil { queued.says = before }
            }
        }
        let onItsWay = warning.map { sending.contains($0.id) } ?? false
        if onItsWay { turned.insert(queued.id) }
        // A goodbye that's still trying would flush the loo this lands in.
        if let landing = queued.brewed { PlayRoom.goodbyes.removeValue(forKey: landing)?.cancel() }
        guard let person = owner, account != nil else {
            // Nothing here tries it, so it isn't on its way any more.
            sending.remove(queued.id)
            changeOutbox(of: owner) { $0.replace(queued.id, with: queued); $0.failed(queued.id, now: now()) }
            stopped[entry.id] = nil
            return (entry.id, .queued, nil)
        }
        // Saved first, so a drop the app closes on is sent when it opens again. Its key keeps that from making a second one.
        sending.insert(queued.id)
        changeOutbox(of: owner) { $0.replace(queued.id, with: queued) }
        let (before, savedAt) = (firstTries[person], now())
        let run = Task { [queued] in
            let earlier = await before?.value
            var next = queued
            if onItsWay {
                let refused = if earlier?.entry == entry.id, case .loggedOnly? = earlier?.outcome { true } else { false }
                next = afterItsWarning(queued, picked: picked, savedAt: savedAt, refused: refused)
            }
            return await tryFirst(next, entry: entry.id, live: live, too: too, for: person, in: session)
        }
        firstTries[person] = run
        return await run.value
    }

    /// The 🚨 this came from was on its way when this was saved in its place, and now that's over. If it got there, this goes
    /// to whoever you picked this time, even if they heard the 🚨. The API tells nobody twice who's sent two with one key, so
    /// that takes a key of its own. You may have signed out since, so it looks wherever this is saved.
    private func afterItsWarning(_ saved: OutboxDrop, picked: OutboxDrop, savedAt: Date, refused: Bool) -> OutboxDrop {
        // iOS may have sent its copy by now, and then a second key would make a second poo.
        guard sentByIPhone[saved.id] == nil, now().timeIntervalSince(savedAt) < IPhoneSends.headStart, let entry = saved.logEntry else { return saved }
        var own = picked
        own.brewed = logHolding(entry)?.log.entries.first { $0.id == entry }?.dropID
        guard own.brewed != nil || refused else { return saved }
        let holders = [account?.id].compactMap(\.self) + outboxFile.shelved
        // Deleted meanwhile, it's in none.
        guard let holder = holders.first(where: { savedOutbox(of: $0).items.contains { $0.id == saved.id } }) else { return saved }
        sending.remove(saved.id)
        sending.insert(own.id)
        changeOutbox(of: holder) { $0.replace(saved.id, with: own) }
        return own
    }

    /// A try that starts this long after the poo happened says when that was. A prompt one leaves it to the server, whose
    /// clock is right even when the phone's isn't. So does a 🚨 that took over a day, which the server would refuse.
    private static let slowStart: TimeInterval = 10

    /// Keys of 🚨s that became something while on their way. What each became is saved under that key now, so how the 🚨's
    /// own try went changes nothing there.
    @ObservationIgnored private var turned: Set<String> = []
    private func hasTurned(_ drop: OutboxDrop) -> Bool { drop.type == .warning && turned.contains(drop.id) }

    private func tryFirst(_ queued: OutboxDrop, entry: UUID, live: String?, too: String?, for owner: String?, in session: Int) async -> (entry: UUID, outcome: DropOutcome, dropID: String?) {
        let says = queued.says ?? Says()
        defer { if !hasTurned(queued) { sentByIPhone[queued.id] = nil } }
        do {
            // Whoever is signed in now may not be whose drop this is.
            guard await waitingWent(for: owner), self.session == session else { throw PoopalzServiceError.unreachable }
            if unsendable.contains(entry) { throw PoopalzServiceError.api(status: 410, code: "drop_deleted", message: "") }
            if let drop = sentByIPhone[queued.id] { return sentAlready(drop, queued, entry: entry, for: owner) }
            let at = (Self.slowStart..<Outbox.maxAge).contains(now().timeIntervalSince(queued.at)) ? queued.at : nil
            let drop = try await api.sendDrop(type: queued.type, to: queued.audience, clientID: queued.id, at: at, live: live, too: too, loo: .anyone, says: says, brewed: queued.brewed)
            settle(queued, for: owner) { $0.remove(queued.id) }
            if isHere(owner) {
                delivered(drop, logEntry: entry)
                noteWords(says.words, wentWith: drop)
            } else {
                link(drop, to: entry)
            }
            offline = false
            stopWaiting(queued, .sent(recipients: drop.recipientCount))
            return (entry, .sent(recipients: drop.recipientCount), drop.id)
        } catch {
            noteFailure(error, for: owner, in: session)
            if let drop = sentByIPhone[queued.id] { return sentAlready(drop, queued, entry: entry, for: owner) }
            let isDeleted = unsendable.contains(entry)
            switch isDeleted ? .drop : Outbox.disposition(for: error) {
            case .retry:
                // Finding out here that you're signed out, it waits until you're back.
                settle(queued, for: owner) { $0.failed(queued.id, now: now()) }
                if let words = says.words, isHere(owner) { remember(words) }
                // That was about the 🚨 this came from.
                stopped[entry] = nil
                return (entry, .queued, nil)
            case .drop:
                settle(queued, for: owner) { $0.remove(queued.id) }
                let outcome = DropOutcome.loggedOnly(isDeleted ? Self.deletedWords : "Logged privately. \(error.localizedDescription)")
                stopWaiting(queued, outcome)
                return (entry, outcome, nil)
            }
        }
    }

    /// iOS got there first.
    private func sentAlready(_ drop: Drop, _ queued: OutboxDrop, entry: UUID, for owner: String?) -> (entry: UUID, outcome: DropOutcome, dropID: String?) {
        settle(queued, for: owner) { $0.remove(queued.id) }
        if isHere(owner) { noteWords(queued.says?.words, wentWith: drop) }
        return (entry, .sent(recipients: drop.recipientCount), drop.id)
    }

    private func noteWords(_ words: String?, wentWith drop: Drop) {
        guard let words else { return }
        if drop.words == nil { leftBehind = drop.id } else { remember(words) }
    }

    /// The drop whose words didn't go with it.
    @ObservationIgnored private var leftBehind: String?

    /// The line of ours you last sent for each kind, so the card starts at another.
    private(set) var lastLines: [String: Int] = [:]

    /// The last three you wrote, newest first.
    var ownWords: [String] { defaults.stringArray(forKey: Keys.ownWords) ?? [] }

    func remember(_ words: String) { defaults.set(Array(([words] + ownWords.filter { $0 != words }).prefix(3)), forKey: Keys.ownWords) }

    /// The 🚨 in your log to turn into something: the one a screen is about, even if another phone or a shortcut got there first, or one from the last hour.
    private func brewing(_ dropID: String? = nil) -> GutLogEntry? {
        if let dropID, let one = log.entries.last(where: { $0.dropID == dropID }) { return one }
        return log.entries.last.flatMap { $0.type == .warning && now().timeIntervalSince($0.at) < 3600 ? $0 : nil }
    }

    /// "It's happening!", from the loo you were waiting in. Your pals hear if they answered the 🚨, and see it land if they're there.
    func land(_ type: PooType, in room: PlayRoom) async {
        // From here on it's about the landing, whichever poo that turns out to be. The 🚨 may be too old, or landed already.
        stillSaysWaiting.removeAll { $0.room == nil || $0.room === room }
        let result = await drop(type, to: .pals([]), brewed: room.dropID)
        let words = { [weak self] (outcome: DropOutcome) -> String in
            if case .sent(let recipients) = outcome, recipients != 0 { return "Your pals can see how it ended." }
            return self?.words(for: outcome, to: .pals([])) ?? ""
        }
        room.land(type, dropID: result.dropID, saying: words(result.outcome))
        sayWhenItStopsWaiting(result, in: room, words)
    }

    /// Whether your log keeps roughly where each one was. Off until you turn it on, and off again once any of your phones forgets.
    var remembersWhere: Bool { rememberingWhere[logID ?? ""].map { $0 > log.forgot ?? .distantPast } ?? false }
    /// When each account turned it on, on this phone.
    private var rememberingWhere: [String: Date] { didSet { defaults.set(rememberingWhere, forKey: Keys.rememberWhere) } }

    /// iOS turned it off, not you. "Allow Once" does that by the next poo. Until you turn it on again, or forget.
    var stoppedRememberingWhere: Bool { !remembersWhere && whereStopped[logID ?? ""].map { $0 > log.forgot ?? .distantPast } ?? false }
    /// Me says so until you've been to Settings, which says why.
    var saysWhereStopped: Bool { stoppedRememberingWhere && whereStopped[logID ?? ""] != whereStopSeen[logID ?? ""] }
    private var whereStopped: [String: Date] { didSet { defaults.set(whereStopped, forKey: Keys.whereStopped) } }
    private var whereStopSeen: [String: Date] { didSet { defaults.set(whereStopSeen, forKey: Keys.whereStopSeen) } }

    func sawWhereStopped() { if saysWhereStopped { whereStopSeen[logID ?? ""] = whereStopped[logID ?? ""] } }

    /// False when iOS says no.
    func rememberWhere() async -> Bool {
        guard let id = logID else { return false }
        rememberingWhere[id] = max(now(), (log.forgot ?? .distantPast).addingTimeInterval(0.001))
        guard await whereabouts(true) == .notAllowed else {
            whereStopped[id] = nil
            return true
        }
        rememberingWhere[id] = nil
        return false
    }

    /// Stops, and forgets where all the others were, on all your phones.
    func forgetWhere() {
        rememberingWhere[logID ?? ""] = nil
        let now = now()
        changeLog { $0.forgetSpots(now: now) }
    }

    private func noteWhere(_ entry: UUID) {
        guard remembersWhere, let id = logID else { return }
        Task {
            let found = await whereabouts(false)
            // Turned off in the iPhone's Settings, or "Allow Once" ran out, so the switch says so too.
            if found == .notAllowed, rememberingWhere[id] != nil { (rememberingWhere[id], whereStopped[id]) = (nil, now()) }
            guard case .here(let spot) = found, remembersWhere, log.entries.contains(where: { $0.id == entry }) else { return }
            changeLog { $0.setSpot(spot, on: entry) }
        }
    }

    /// Your year, or your month, when it's time for one.
    var review: Review? { Review.due(log, asOf: now()) }

    /// Adds a drop to the log and tells nobody. One you had brewing becomes this one.
    @discardableResult func logPrivately(_ type: PooType, brewed: String? = nil) -> GutLogEntry {
        if type != .warning, var landing = brewing(brewed) {
            let (id, now) = (landing.id, now())
            changeLog { $0.edit(id, now: now) { $0.type = type } }
            landing.type = type
            return landing
        }
        noteZone()
        let entry = GutLogEntry(type: type, at: now())
        changeLog { $0.add(entry) }
        noteWhere(entry.id)
        return entry
    }

    /// What to say once a drop is done.
    func words(for outcome: DropOutcome, to audience: Audience, asleep: Bool = false) -> String {
        if logUnsaved { return Self.unsavedWords }
        switch outcome {
        case .queued: return account == nil ? Self.signedOutWords : asleep ? Self.queuedAsleepWords : Self.queuedWords
        case .loggedOnly(let words): return words
        case .sent(let recipients):
            let count = recipients ?? { if case .pals(let ids) = audience { ids.count } else { pals.count } }()
            return switch count {
            case 0: "Logged and posted to your feed. Invite pals to share the joy."
            case 1: "Sent to 1 pal."
            default: "Sent to \(count) pals."
            }
        }
    }

    private func delivered(_ drop: Drop, logEntry: UUID?) {
        // Deleted while it was on its way.
        if let logEntry, unsendable.contains(logEntry) { return deleteDrops([drop.id]) }
        if let logEntry {
            // A 🚨 may have become another drop, or gone to more pals.
            let before = log.entries.first { $0.id == logEntry }
            // Late word of a 🚨 that iOS has since landed.
            if drop.type == .warning, let before, before.type != .warning, before.dropID == drop.id { return }
            changeLog { $0.setDropID(drop.id, on: logEntry) }
            // Whoever missed it may have it now. Showing them is still yours to do.
            neverGot[logEntry] = nil
            if before?.shown != nil { showAgain([before?.dropID, drop.id].compactMap(\.self)) }
        }
        let me = account.map { PersonRef(id: $0.id, name: $0.name, handle: $0.handle) } ?? PersonRef(id: "me", name: displayName ?? "You")
        if let index = feed.firstIndex(where: { $0.id == drop.id }) {
            (feed[index].type, feed[index].words, feed[index].ourLine) = (drop.type, drop.words, drop.ourLine)
        } else if feedExhausted || drop.at >= feed.last?.at ?? .distantPast {
            // Older than what's loaded, it comes with its page.
            feed.insert(FeedItem(id: drop.id, from: me, type: drop.type, at: drop.at, mine: true, words: drop.words, ourLine: drop.ourLine), at: 0)
            feed.sort { $0.at > $1.at }
        }
        // Its time was changed while it was on its way.
        if let logEntry, toMove.contains(logEntry.uuidString) { Task { await sendMoves() } }
    }

    /// Its owner has signed out, so there's no feed of theirs to put it in, but their log still has to know it was sent.
    private func link(_ drop: Drop, to entry: UUID) {
        guard let (id, theirs) = logHolding(entry) else { return }
        let before = theirs.entries.first { $0.id == entry }
        neverGot[entry] = nil
        if before?.shown != nil {
            let waiting = Set(defaults.stringArray(forKey: toShowKey(id)) ?? [])
            defaults.set(Array(waiting.union([before?.dropID, drop.id].compactMap(\.self))), forKey: toShowKey(id))
        }
        if id == logID {
            changeLog { $0.setDropID(drop.id, on: entry) }
        } else {
            saver(of: file(of: id)).change { $0.setDropID(drop.id, on: entry) }
        }
    }

    /// The log an entry is in, and whose it is. It moves along when they sign in to an account they already had.
    private func logHolding(_ entry: UUID) -> (id: String?, log: GutLog)? {
        func has(_ log: GutLog) -> Bool { log.entries.contains { $0.id == entry } }
        if has(log) { return (logID, log) }
        // One that couldn't be saved yet may have no file.
        let others = Set(((try? logFile.shelved()) ?? []) + (savers.values.map(\.file.shelfOwner) + [defaults.string(forKey: Keys.logOwner)]).compactMap(\.self))
        for id in others where id != logID && !deleted.contains(id) {
            let one = saver(of: file(of: id))
            defer { letGo(of: one) }
            if has(one.log) { return (id, one.log) }
        }
        return nil
    }

    /// The first try is over. The drop may have moved meanwhile, if its owner signed in to an account they already had, and
    /// they may have signed out of that one since.
    private func settle(_ drop: OutboxDrop, for owner: String?, _ change: (inout Outbox) -> Void) {
        if hasTurned(drop) { return }
        sending.remove(drop.id)
        for id in Set([owner, account?.id].compactMap(\.self) + outboxFile.shelved) { changeOutbox(of: id, change) }
        scheduleRetry()
    }

    private func savedOutbox(of id: String?) -> Outbox { id != nil && id == account?.id ? queue : (id.map(outboxFile.shelf) ?? outboxFile).load() }

    /// Changes someone's saved drops, whether or not they're still the one signed in.
    private func changeOutbox(of owner: String?, _ change: (inout Outbox) -> Void) {
        if let owner, deleted.contains(owner) { return }
        let file = owner.map(outboxFile.shelf) ?? outboxFile
        let isHere = owner != nil && owner == account?.id
        let before = isHere ? queue : file.load()
        var after = before
        change(&after)
        guard after != before else { return }
        if isHere { queue = after }
        try? file.save(after)
    }

    private func saveOutbox() {
        if let id = account?.id { try? outboxFile.shelf(for: id).save(queue) }
    }

    /// Sends what's waiting: on launch, on foreground, when the network comes back (`force`), and on each backoff.
    /// The client id makes a resend safe: the API answers a repeat with the original drop.
    func flushOutbox(force: Bool = false) async {
        await stayingAwake {
            if force { await sendDeletes() }
            await sendWaiting(force: force)
            await sendMoves()
            if force { await sendFindable() }
        }
    }

    /// Those already waiting go before a new one, so your pals hear in the order things happened. One the server fails on
    /// doesn't hold up the rest, as it could for a day. False when the server can't be reached, or they've signed out.
    private func waitingWent(for owner: String?) async -> Bool {
        while let flushing, flushing.owner == owner { guard await flushing.run.value else { return false } }
        guard account?.id == owner else { return false }
        return await sendWaiting(force: true)
    }

    @discardableResult private func sendWaiting(force: Bool) async -> Bool {
        guard !outbox.isEmpty, let id = account?.id, flushing?.owner != id else { return true }
        let session = session
        let run = Task { await sendEach(force: force, for: id, in: session) }
        flushing = (id, session, run)
        return await run.value
    }

    private func sendEach(force: Bool, for id: String, in session: Int) async -> Bool {
        defer { if flushing?.owner == id, flushing?.session == session { flushing = nil } }
        guard self.session == session else { return false }
        var reached = true
        for item in outbox.due(now: now(), force: force) {
            // Deleted since, or a 🚨 that turned into something.
            guard queue.items.contains(item) else { continue }
            do {
                let drop = if item.earlier == true {
                    try await api.sendEarlier(type: item.type, to: item.audience, clientID: item.id, at: item.at, says: item.says ?? Says())
                } else {
                    try await api.sendDrop(type: item.type, to: item.audience, clientID: item.id, at: item.at, live: nil, too: item.too, loo: nil, says: item.says ?? Says(), brewed: item.brewed)
                }
                // Signed out meanwhile: it's still in their own outbox, and sending it again makes no second drop.
                guard account?.id == id else { return false }
                offline = false
                // A 🚨 that turned into something on the way: that goes under the same key, and is still to be sent.
                guard queue.items.contains(item) else {
                    if let entry = item.logEntry, unsendable.contains(entry) { deleteDrops([drop.id]) }
                    continue
                }
                queue.remove(item.id)
                delivered(drop, logEntry: item.logEntry)
                stopWaiting(item, .sent(recipients: drop.recipientCount))
            } catch {
                guard account?.id == id else { return false }
                guard queue.items.contains(item) else { continue }
                noteFailure(error, for: id, in: session)
                // Signed out by the answer: the rest wait for them too.
                guard account?.id == id else { return false }
                switch Outbox.disposition(for: error) {
                case .retry: queue.failed(item.id, now: now())
                case .drop:
                    queue.remove(item.id)
                    if case .api(_, "stale_drop", _)? = error as? PoopalzServiceError {
                        tooOld += 1
                        stopWaiting(item, .loggedOnly(Self.tooOldWords))
                    } else {
                        stopWaiting(item, .loggedOnly("Logged privately. \(error.localizedDescription)"))
                    }
                }
                if (error as? PoopalzServiceError) == .unreachable {
                    // Still offline: the rest wait too.
                    for rest in outbox.due(now: now(), force: true) where rest.id != item.id { queue.failed(rest.id, now: now()) }
                    // The API says when one is too old, unless iOS already got it there. With no answer, that's worked out here.
                    let stale = queue.pruneStale(now: now())
                    tooOld += stale.count
                    for one in stale { stopWaiting(one, .loggedOnly(Self.tooOldWords)) }
                    reached = false
                    break
                }
            }
            saveOutbox()
        }
        saveOutbox()
        scheduleRetry()
        return reached
    }

    /// How many of yours got too old to send, and you haven't been told.
    private(set) var tooOld = 0 { didSet { if let id = account?.id { defaults.set(tooOld, forKey: "\(Keys.tooOld).\(id)") } } }

    /// What to say about those, once.
    func sayTooOld() -> String? {
        guard tooOld > 0 else { return nil }
        defer { tooOld = 0 }
        return tooOld == 1 ? "One poo waited a day to send, so your pals weren't told. It's still in your log." : "\(tooOld) poos waited a day to send, so your pals weren't told. They're still in your log."
    }

    private func scheduleRetry() {
        retry?.cancel()
        guard let next = outbox.nextAttempt else { return }
        let wait = max(1, next.timeIntervalSince(now()))
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            // Its own task, so setting the next retry can't cut short what this one is sending.
            Task { await self?.flushOutbox() }
        }
    }

    // MARK: How it went

    /// "How'd it go?" was up, and they closed it.
    func asked(_ id: UUID) {
        // They deleted it from there.
        guard log.entries.contains(where: { $0.id == id }) else { return }
        let saved = log.entries.first { $0.id == id }?.hasDetails == true || privatePictures.has(id)
        if !saved {
            skipped = id
            defaults.set(id.uuidString, forKey: skippedKey)
        }
        telemetry.count(saved ? .detailsSaved : .detailsSkipped)
    }

    /// Your last one, for the line under the wheel, until you've said how it went, closed it empty or half a day has gone.
    /// 🚨 hasn't gone anywhere yet.
    var unasked: GutLogEntry? {
        guard let last = log.entries.last, last.type != .warning, !last.hasDetails, !privatePictures.has(last.id), last.id != skipped, last.id.uuidString != defaults.string(forKey: skippedKey), now().timeIntervalSince(last.at) < 12 * 3600 else { return nil }
        return last
    }

    /// Changes how a logged drop went. They leave this phone only inside the locked backup.
    func addDetails(to id: UUID, bristol: BristolType?, notices: Set<GutNotice>) {
        changeDetails(of: id) { ($0.bristol, $0.notices) = (bristol, notices) }
    }

    /// Keeps a private picture with an entry. One that arrives after its entry has gone is dropped, as nothing would ever delete it.
    func keepPicture(_ image: UIImage, for id: UUID) async throws {
        guard let small = await Task.detached(operation: { PrivatePictures.small(image) }).value else { throw CocoaError(.fileReadCorruptFile) }
        guard log.entries.contains(where: { $0.id == id }) else { return }
        try privatePictures.keep(small, for: id)
        telemetry.count(.keptPicture)
    }

    /// The pals who can see it see the change too.
    func changeDetails(of id: UUID, _ change: @escaping (inout GutLogEntry) -> Void) {
        let now = now()
        changeLog { $0.edit(id, now: now, change) }
        guard let entry = log.entries.first(where: { $0.id == id }) else { return }
        if entry.shown?.isEmpty == false { showAgain([entry.dropID].compactMap(\.self)) }
    }

    // MARK: The inner bowl

    /// The pals you show how it went, the last ones you picked.
    var innerBowl: [Pal] { pals.filter { log.bowl?.pals.contains($0.id) == true } }

    /// Who you tried to show a poo they were never told about, so there's nothing in their feed to show it on.
    private(set) var neverGot: [UUID: Set<String>] = [:]

    /// Shows one of your drops to exactly these pals, now or next week. Each of them hears once that you did, never what.
    func show(_ id: UUID, to ids: Set<String>) {
        let (isNewBowl, now) = (!ids.isEmpty && log.bowl?.pals != ids, now())
        neverGot[id] = nil
        changeLog {
            if isNewBowl { $0.setBowl(ids, now: now) }
            $0.show(id, to: ids, now: now)
        }
        showAgain(log.entries.filter { $0.id == id }.compactMap(\.dropID))
    }

    /// The drops whose pals haven't got the newest details yet, kept until they have.
    private var toShow: Set<String> {
        get { Set(defaults.stringArray(forKey: toShowKey(owner)) ?? []) }
        set { defaults.set(Array(newValue), forKey: toShowKey(owner)) }
    }
    private func toShowKey(_ owner: String?) -> String { "\(Keys.toShow).\(owner ?? "")" }

    private func showAgain(_ drops: [String]) {
        guard !drops.isEmpty, account != nil else { return }
        toShow.formUnion(drops)
        guard showing == nil else { return }
        showing = Task {
            // In case there's another tap coming.
            try? await Task.sleep(for: .seconds(1))
            await sendDetails()
            showing = nil
        }
    }

    /// Gets your key to the inner bowl and your pals', and sends what's waiting to be shown.
    func syncBowl() async {
        if showing == nil {
            showing = Task {
                await sendDetails()
                showing = nil
            }
        }
        await showing?.value
    }

    /// One at a time, so an older answer never lands on a newer one.
    private func sendDetails() async {
        guard let id = account?.id, isSignedIn, logID == id else { return }
        let session = session
        let api = api.lockedLogOfThisSession()
        let isHere = { self.session == session && self.account?.id == id }
        do {
            try await bowl.refresh(accountID: id, api: api, isHere: isHere)
            let shown = { drop in self.log.entries.first { $0.dropID == drop && $0.shown?.isEmpty == false } }
            var refused: Set<String> = []
            while isHere(), let drop = toShow.subtracting(refused).first {
                // Taken back, or gone from the log, so nobody sees it any more.
                let entry = shown(drop)
                let locked = entry.flatMap(ShownDetails.init).map { bowl.lock($0, for: entry?.shown ?? [], drop: drop) } ?? [:]
                let seen: [String]
                do {
                    seen = try await api.show(locked, of: drop)
                } catch PoopalzServiceError.api(404, _, _) {
                    // The drop is gone too.
                    seen = Array(locked.keys)
                } catch PoopalzServiceError.api(let status, _, _) where (400..<500).contains(status) && ![401, 429].contains(status) {
                    // Kept for next time, without holding up the others.
                    refused.insert(drop)
                    continue
                }
                guard isHere() else { return }
                guard shown(drop) == entry else { continue }
                toShow.remove(drop)
                let left = Set(locked.keys).subtracting(seen)
                if let entry, !left.isEmpty {
                    neverGot[entry.id] = left
                    let now = now()
                    changeLog { $0.show(entry.id, to: (entry.shown ?? []).subtracting(left), now: now) }
                }
            }
        } catch {
            // It's kept, and tried again the next time the feed is.
        }
    }

    /// On the poo you're having, so a badge goes wherever your log does.
    private func earn(_ badge: Badge) {
        guard let last = log.entries.last, now().timeIntervalSince(last.at) < 7200, !log.badges.contains(badge) else { return }
        telemetry.count(.badgeEarned)
        changeLog { _ = $0.earn(badge, on: last.id) }
    }

    /// The change is in `log` at once, and is saved and backed up from there. `how` can run twice, the second time on a log
    /// that holds more, so it finds entries by id. Make new ids and read the clock before this.
    private func changeLog(_ how: @escaping (inout GutLog) -> Void) {
        saver.change(how)
        backUpLog(after: .seconds(3))
    }

    /// Backs the log up, waiting first in case you're about to add details.
    private func backUpLog(after wait: Duration = .zero) {
        backingUp?.cancel()
        backingUp = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled else { return }
            // Its own task, so a drop logged meanwhile can't cut a save short.
            Task { await self?.syncLog() }
        }
    }

    func syncLog() async {
        // Someone who updated while signed in hasn't claimed theirs yet.
        claimLog()
        let hadFailed = savers.values.contains(where: \.failed)
        for one in savers.values { one.retry() }
        for one in savers.values { await one.saved() }
        // What waited for one of those can go on now.
        if hadFailed { claimLog() }
        guard let id = account?.id, isSignedIn, logID == id else { return }
        let session = session
        await backup.sync(accountID: id, log: { self.session == session && self.account?.id == id ? self.log : nil }) { merged in
            guard merged != self.log else { return }
            let removed = Set(self.log.entries.map(\.id)).subtracting(merged.entries.map(\.id))
            self.privatePictures.delete(removed)
            // Ones another phone of yours deleted by themselves. It couldn't know if this one was sending any, or had just sent it.
            let drops = { (log: GutLog) in Set((log.deletedDrops ?? [:]).values.joined()) }
            self.deleteDrops(drops(merged).subtracting(drops(self.log)) + self.stopSending(removed.filter { merged.deletedDrops?[$0.uuidString] != nil }))
            // Another phone of yours changed or deleted one that pals see, and may not have known that they do.
            let now = Dictionary(merged.entries.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
            let changed = self.log.entries.filter { old in (old.shown ?? now[old.id]?.shown) != nil && now[old.id] != old }
            // Merged, as this can run again after you've logged another.
            self.saver.change { $0 = GutLog.merging(phone: $0, server: merged) }
            self.showAgain(changed.flatMap { [$0.dropID, now[$0.id]?.dropID].compactMap(\.self) }.filter { !self.gone.contains($0) })
        }
    }

    /// Deletes your backup and stops making one.
    func turnOffBackup() async throws { try await changeBackup { try await backup.turnOff(accountID: $0) } }

    func turnOnBackup() async {
        if let id = account?.id { backup.turnOn(accountID: id) }
        await syncLog()
    }

    /// Backs up this phone's log instead of a backup it can't open. `version` is the one you agreed to lose.
    func startBackupOver(losing version: Int) async throws {
        let session = session
        do {
            try await changeBackup { id in
                try await backup.startOver(accountID: id, losing: version) { self.session == session && self.account?.id == id ? self.log : nil }
            }
        } catch {
            // It may have landed all the same, which a sync finds out.
            Task { await syncLog() }
            throw error
        }
        await syncLog()
    }

    enum PastedKey { case taken, notAKey, forAnotherLog }

    /// Keeps a backup key copied from your other phone, then tries it. Nothing is said once you've signed out.
    func pasteBackupKey(_ key: String) -> Task<PastedKey, Never> {
        let (id, session) = (account?.id, session)
        let isKey = id.map { (try? backup.paste(key, accountID: $0)) == true }
        return Task {
            guard let isKey else { return .taken }
            guard isKey else { return .notAKey }
            await syncLog()
            // Signing out stops the sync before it tries the key.
            guard self.session == session, account?.id == id else { return .taken }
            return backup.status == .needsKey ? .forAnotherLog : .taken
        }
    }

    /// If it fails once you've signed out, whoever is here now isn't told: it wasn't theirs.
    private func changeBackup(_ change: (String) async throws -> Void) async throws {
        guard let id = account?.id else { return }
        let session = session
        do { try await change(id) } catch where self.session == session && account?.id == id { throw error } catch {}
    }

    var streak: Int { log.streak(asOf: now()) }
    var report: GutReport { GutReport(log: log, asOf: now()) }
    var redFlags: [RedFlag] { RedFlag.check(log, asOf: now()) }

    // MARK: Pals

    func refreshPals() async {
        guard let id = account?.id else { return }
        let session = session
        do {
            let list = try await api.pals()
            guard account?.id == id else { return }
            (pals, requests, suggestions, waiting) = (list.pals, list.requests, list.suggestions, list.invites.filter { $0.joinedId == nil })
            asked = list.asked ?? []
            joinedIDs = Set(list.invites.compactMap(\.joinedId))
            savePals()
            if defaults.dictionary(forKey: Keys.sawStreaks) == nil, pals.allSatisfy({ $0.streak != nil }) { sawStreaks() }
            for invite in list.invites where invited[invite.code] != nil {
                guard let id = invite.joinedId else { continue }
                forget(invite.code)
                justJoined = pals.first { $0.id == id }
            }
            offline = false
            await sayWhereInvitesWent()
        } catch { noteFailure(error, for: id, in: session) }
    }

    /// Everyone you've invited or asked, and where they're at. Someone who said yes stays for a week.
    var inviteList: [Invited] {
        let fresh = pals.filter { ($0.since ?? .distantPast) > now().addingTimeInterval(-7 * 86_400) }
        var said = fresh.filter { joinedIDs.contains($0.id) }
        var open: [Invited] = []
        for invite in waiting {
            let person = invited[invite.code]
            // They joined some other way, such as your handle, so the invite never heard. Their name is all there is to go on.
            if let person, let pal = pals.first(where: { !joinedIDs.contains($0.id) && $0.name.caseInsensitiveCompare(person.name) == .orderedSame && ($0.since ?? .distantPast) > invite.at }) {
                if fresh.contains(pal), !said.contains(pal) { said.append(pal) }
                continue
            }
            open.append(Invited(id: invite.code, name: person?.name ?? "Someone you invited", status: invite.here == true ? .here : invite.openedAt == nil ? .sent(invite.at) : .opened,
                                invite: invite, nudgedAt: person?.nudgedAt))
        }
        return open + asked.map { pal in
            let id = "@\(pal.handle ?? pal.id)"
            return Invited(id: id, name: pal.name, status: .here, nudgedAt: invited[id]?.nudgedAt)
        } + said.map { Invited(id: $0.id, name: $0.name, status: .pals) }
    }

    /// One nudge a day each, so nobody gets pestered.
    func canNudge(_ person: Invited) -> Bool {
        person.status != .pals && (person.nudgedAt ?? .distantPast) < now().addingTimeInterval(-86_400)
    }

    func nudged(_ person: Invited) {
        changeInvited(of: owner) { $0[person.id, default: Invitee(name: person.name, contact: "")].nudgedAt = now() }
        if let invite = person.invite { textWent(for: invite.code) }
    }

    /// Makes an invite for one person and remembers who it's for.
    func invite(_ person: Invitee) async throws -> Invite {
        let owner = owner
        let invite = try await api.createInvite()
        changeInvited(of: owner) { $0[invite.code] = person }
        return invite
    }

    func inviteSent(_ invite: Invite) {
        if !waiting.contains(where: { $0.code == invite.code }) { waiting.insert(invite, at: 0) }
        telemetry.count(.inviteSent)
        Task { await askForPush(.joins(invited[invite.code]?.name)) }
        textWent(for: invite.code)
    }

    private func textWent(for code: String) {
        guard invited[code]?.contact.isEmpty == false else { return }
        changeInvited(of: account?.id) { $0[code]?.unsaid = true }
        Task { await sayWhereInvitesWent() }
    }

    private var sayingInvites = false

    /// Tells the server who your texts went to, so an invite is waiting when they sign up. What doesn't get through goes
    /// again with the next look at your pals.
    private func sayWhereInvitesWent() async {
        guard !sayingInvites else { return }
        sayingInvites = true
        defer { sayingInvites = false }
        let owner = account?.id
        while account?.id == owner, let (code, person) = invited.first(where: { $0.value.unsaid == true }) {
            do { try await api.inviteSent(code: code, number: AccountContact.surelyPlusOne(person.contact), email: person.email) } catch { return }
            changeInvited(of: owner) { $0[code]?.unsaid = nil }
        }
    }

    /// Your link went out to someone, but only they and you know who.
    func linkShared() {
        telemetry.count(.inviteSent)
        Task { await askForPush(.joins(nil)) }
    }

    /// Takes an invite back: its link stops working.
    func cancelInvite(_ code: String) async throws {
        waiting.removeAll { $0.code == code }
        forget(code)
        try await api.cancelInvite(code: code)
    }

    private func forget(_ code: String) { changeInvited(of: account?.id) { $0[code] = nil } }

    func setFindable(_ on: Bool) async throws {
        // Off is kept until it works, so nothing older can turn it back on. A try at on that fails leaves what you left on.
        if !on { findableToSend = false } else if findableToSend == false { findableToSend = nil }
        let (id, session) = (account?.id, session)
        // One on its way goes first, so what you chose last is what stays. Someone else may have signed in by then.
        await sendingFindable?.value
        guard account?.id == id, self.session == session else { return }
        tookFindable(on, try await api.setFindable(on), for: id, in: session)
    }

    /// What you chose for "Let pals find me" that the server hasn't taken yet: on, from joining, or off.
    private(set) var findableToSend: Bool? {
        didSet { if let id = account?.id { defaults.set(findableToSend, forKey: findableToSendKey(id)) } }
    }
    private func findableToSendKey(_ id: String) -> String { "\(Keys.findableToSend).\(id)" }

    /// The switch says on until the server has said it's off.
    var showsFindable: Bool { account?.findable == true || findableToSend != nil }

    @ObservationIgnored private var sendingFindable: Task<Void, Never>?

    /// Any failure is tried again when the app opens or the network comes back.
    private func sendFindable() async {
        while let sendingFindable { await sendingFindable.value }
        guard let on = findableToSend, let id = account?.id else { return }
        let session = session
        let run = Task {
            defer { sendingFindable = nil }
            do {
                tookFindable(on, try await api.setFindable(on), for: id, in: session)
            } catch { noteFailure(error, for: id, in: session) }
        }
        sendingFindable = run
        await run.value
    }

    private func tookFindable(_ on: Bool, _ answer: Account, for id: String?, in session: Int) {
        refresh(answer)
        if account?.id == id, self.session == session, findableToSend == on { findableToSend = nil }
    }

    func hide(_ suggestion: Suggestion) async throws {
        try await api.hideSuggestion(id: suggestion.id)
        suggestions.removeAll { $0.id == suggestion.id }
    }

    /// Asks someone by handle. The pal when they had already asked you, nil when it's now up to them. `person` is who
    /// they are in your contacts, for a nudge.
    @discardableResult func ask(handle: String, person: Invitee? = nil) async throws -> Pal? {
        let owner = owner
        let pal = try await api.askPal(handle: handle)
        if let person, pal == nil { changeInvited(of: owner) { $0["@\(handle)"] = person } }
        guard account?.id == owner else { return pal }
        await refreshPals()
        if let name = pal?.name { await askForPush(.drops(name)) } else { await askForPush(.saysYes("@\(handle)")) }
        return pal
    }

    /// Replaces your link. The old one stops working.
    func newInviteLink() async throws { refresh(try await api.newInviteCode()) }

    /// Says yes or no to someone who asked. They hear about a yes only.
    func answer(_ request: Pal, yes: Bool) async throws {
        try await api.answerRequest(id: request.id, yes: yes)
        requests.removeAll { $0.id == request.id }
        await refreshPals()
        if yes { await askForPush(.drops(request.name)) }
    }

    /// Adds a pal by code or link, or asks someone by handle. Nil when it's now up to them.
    func addPal(byAny input: String) async throws -> Pal? {
        let typed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.hasPrefix("@") {
            // A bare word can be a code or a handle.
            do { return try await addPal(code: typed) } catch let error as PoopalzServiceError where error.isNotFound && !typed.contains("/") {}
        }
        return try await ask(handle: typed.drop { $0 == "@" }.lowercased())
    }

    func addPal(code input: String) async throws -> Pal {
        guard let code = InviteLink.code(fromInput: input) else {
            throw PoopalzServiceError.api(status: 400, code: "bad_code", message: "That doesn't look like a pal code.")
        }
        let pal = try await api.addPal(inviteCode: code)
        stepError = nil
        if !pals.contains(where: { $0.id == pal.id }) {
            pals.append(pal)
            telemetry.count(.inviteAccepted)
        }
        savePals()
        await askForPush(.drops(pal.name))
        return pal
    }

    func mute(_ pal: Pal, _ on: Bool) async throws {
        try await api.mutePal(id: pal.id, on)
        if let i = pals.firstIndex(where: { $0.id == pal.id }) { pals[i].muted = on }
        savePals()
    }

    func removePal(_ pal: Pal) async throws {
        try await api.removePal(id: pal.id)
        partWays(pal)
    }

    /// Ends it for good, and hides each other's drops. A report also asks us to look at them.
    func block(_ pal: Pal, report: Bool, drop: String? = nil, picture: String? = nil) async throws {
        try await api.block(id: pal.id, report: report, drop: drop, picture: picture)
        partWays(pal)
    }

    private func partWays(_ pal: Pal) {
        pals.removeAll { $0.id == pal.id }
        requests.removeAll { $0.id == pal.id }
        feed.removeAll { $0.from.id == pal.id }
        savePals()
    }

    private func savePals() {
        knowsPals = true
        if let data = try? JSONEncoder.poopalz.encode(pals) { defaults.set(data, forKey: Keys.pals) }
    }

    /// A kind picked on the widget, for the wheel to turn to. Sending it is still up to you.
    var quickPick: PooType?
    /// Somebody asked for the wheel itself, so whatever is over it goes.
    var clearsWheel = false

    /// Asked for from Control Center or Siri, or to see an idea that's there.
    func openWheel() {
        leavePoopingOffer()
        tab = .wheel
    }

    /// Handles a link the app was opened with. A pal invite waits for a yes: here, or by finishing first run.
    func open(_ url: URL) {
        if QuickDrop.matches(url) {
            leavePoopingOffer()
            // Already on the wheel, this still closes a sheet that's up there. See `sheet(_:)`.
            if tab == .wheel { visit += 1 } else { tab = .wheel }
            clearsWheel = true
            InviteTexter.putAway()
            quickPick = QuickDrop.kind(in: url)
            return
        }
        if url.scheme == "poopalz", url.host() == "pooping" {
            let worked = url.lastPathComponent == "worked"
            Task { await poopingRan(worked) }
            return
        }
        if let link = AccountEmailLink.token(in: url, hosts: [InviteLink.host, "www.\(InviteLink.host)"]) {
            Task { await openSignInLink(link) }
            return
        }
        guard InviteLink.isInvite(url) else { return }
        let code = InviteLink.code(from: url)
        if let code, code == account?.inviteCode { return }
        (pendingInvite, inviter, inviteIsDead) = (code, nil, false)
        InviteTexter.putAway()
        // In first run or already on My Pals, this still closes a sheet that's up there. See `sheet(_:)`.
        if isOnboarded, tab != .pals { tab = .pals } else { visit += 1 }
        leavePoopingOffer()
        // No code could look like that.
        if code == nil { return sayInviteIsDead() }
        askWhoInvited()
        Task { await resumeInvite() }
    }

    private func askWhoInvited() {
        asks += 1
        let ask = asks
        asking = ask
        let patience = answerPatience
        Task {
            try? await Task.sleep(for: patience)
            if asking == ask { asking = nil }
        }
    }

    /// Takes the offer away and says the invite is dead, unless another one has come since.
    func inviteDied(_ code: String) {
        guard pendingInvite == code else { return }
        (pendingInvite, inviter) = (nil, nil)
        sayInviteIsDead()
    }

    private func sayInviteIsDead() {
        inviteIsDead = true
        deadInvites += 1
        // Once you've joined, it's about an invite too, and an earlier one.
        if account != nil { stepError = nil }
    }

    func closeDeadInvite() { inviteIsDead = false }

    /// Picks up the invite you came with, also after the phone closed the app halfway through signing up.
    func resumeInvite() async {
        guard let code = pendingInvite else { return }
        // On a poor connection it keeps asking, so the answer comes when the network does.
        var pause = 1
        if account != nil, !isOnboarded {
            while pendingInvite == code, !isOnboarded, !(await acceptInvite()) {
                guard (try? await Task.sleep(for: .seconds(pause))) != nil else { return }
                pause = min(pause * 2, 30)
            }
            return
        }
        guard inviter == nil else { return }
        if asking == nil { askWhoInvited() }
        while pendingInvite == code, inviter == nil {
            do {
                let from = try await api.inviter(code: code)
                if pendingInvite == code { (inviter, asking) = (from, nil) }
            } catch PoopalzServiceError.unreachable {
                guard (try? await Task.sleep(for: .seconds(pause))) != nil else { return }
                pause = min(pause * 2, 30)
            } catch let error as PoopalzServiceError where error.isUnknownInvite {
                inviteDied(code)
            } catch { return }
        }
    }

    /// An invite pasted on first run, before there's an account. False when no pal is behind it.
    func claimInvite(_ pasted: String) async -> Bool {
        guard let code = InviteLink.code(fromInput: pasted), let from = try? await api.inviter(code: code) else { return false }
        (pendingInvite, inviter, inviteIsDead, asking) = (code, from, false, nil)
        return true
    }

    // MARK: Feed

    static let pageSize = 30

    /// The feed with "Sam joined" in its place among the drops, newest first.
    var feedEntries: [FeedEntry] {
        // Pals from before the oldest loaded drop wait for their page.
        let oldest = feedExhausted || feed.isEmpty ? Date.distantPast : feed.map(\.at).min() ?? .distantPast
        let joins = pals.compactMap { pal in pal.since.flatMap { $0 >= oldest ? FeedEntry.joined(pal, at: $0) : nil } }
        return (feed.map(FeedEntry.drop) + joins).sorted { $0.at > $1.at }
    }

    @discardableResult func refreshFeed() async -> Bool {
        guard let id = account?.id else { feedLoaded = true; return false }
        let session = session
        defer { feedLoaded = true }
        do {
            var page = try await api.feed(before: nil, limit: Self.pageSize)
            var items = page.items
            // A notification can be about one from weeks ago, so this goes down to it.
            let sought = focusedDrop
            let isThere = { items.contains { $0.id == sought } }
            for _ in 0..<10 {
                // The newest are worth having even if an older page doesn't come.
                guard sought != nil, !isThere(), let before = page.nextBefore, let older = try? await api.feed(before: before, limit: Self.pageSize) else { break }
                page = older
                items += page.items
            }
            guard account?.id == id else { return false }
            feed = withoutDeleted(items)
            if tab == .feed { sawReactions() }
            // Or the feed would jump there later, while you're reading it.
            if sought != nil, focusedDrop == sought, !isThere() { focusedDrop = nil }
            nextBefore = page.nextBefore
            feedExhausted = page.nextBefore == nil
            offline = false
            return true
        } catch { noteFailure(error, for: id, in: session) }
        return false
    }

    func loadMoreFeed() async {
        guard !feedExhausted, let nextBefore, let id = account?.id else { return }
        let session = session
        do {
            let page = try await api.feed(before: nextBefore, limit: Self.pageSize)
            // Refreshed meanwhile, so this may not be what comes next.
            guard account?.id == id, self.nextBefore == nextBefore else { return }
            feed += withoutDeleted(page.items).filter { item in !feed.contains { $0.id == item.id } }
            self.nextBefore = page.nextBefore
            feedExhausted = page.nextBefore == nil
        } catch { noteFailure(error, for: id, in: session) }
    }

    /// Your one reaction on a drop: a new emoji replaces your old one, and the same emoji again takes it off.
    func react(to item: FeedItem, with emoji: Chosen) async throws {
        guard let index = feed.firstIndex(where: { $0.id == item.id }) else { return }
        let (id, session) = (account?.id, session)
        let meID = id ?? "me"
        let before = feed[index].reactions
        let removing = before.contains { $0.from.id == meID && $0.chosen == emoji }
        feed[index].reactions.removeAll { $0.from.id == meID }
        if !removing {
            feed[index].reactions.append(Reaction(from: PersonRef(id: meID, name: displayName ?? "You"), emoji: emoji, at: now()))
        }
        do {
            if removing { try await api.unreact(dropID: item.id) } else { try await api.react(dropID: item.id, emoji: emoji, thrown: false) }
        } catch {
            if let index = feed.firstIndex(where: { $0.id == item.id }) { feed[index].reactions = before }
            noteFailure(error, for: id, in: session)
            throw error
        }
    }

    /// Straight from a notification, with the app shut. If it can't go, another one says so.
    func react(toPushed dropID: String, with emoji: ReactionEmoji) async {
        do {
            try await api.react(dropID: dropID, emoji: Chosen(emoji.rawValue), thrown: false)
            telemetry.count(.reactedFromPush)
        } catch {
            let sorry = UNMutableNotificationContent()
            sorry.body = "Your \(emoji.rawValue) didn't go. Tap to see that one."
            sorry.userInfo = ["kind": PushRoute.Kind.reaction.rawValue, "dropId": dropID]
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: dropID, content: sorry, trigger: nil))
        }
        await refreshFeed()
    }

    /// The feed is up, again. What pals reacted with since the last time is news until you leave it.
    func lookedAtFeed() {
        news = defaults.object(forKey: Keys.sawReactions) as? Date ?? now()
        sawReactions()
    }

    private func sawReactions() {
        guard let news else { return }
        defaults.set(max(news, feed.filter(\.mine).flatMap(\.reactions).map(\.at).max() ?? news), forKey: Keys.sawReactions)
    }

    /// Your poos that pals have reacted to since you last looked, the latest first, each with only those reactions.
    var newlyReacted: [FeedItem] {
        guard let news else { return [] }
        return feed.filter(\.mine).compactMap { item in
            var item = item
            item.reactions.removeAll { $0.from.id == account?.id || $0.at <= news }
            return item.reactions.isEmpty ? nil : item
        }.sorted { $0.reactions.map(\.at).max()! > $1.reactions.map(\.at).max()! }
    }

    /// Reactions made after this are news. Nil until the feed has been up.
    private var news: Date?

    /// Pals whose streak with you has gone up since you were last shown it. The first ones this phone hears of aren't news.
    func streaksUp() async -> [Pal] {
        await refreshPals()
        guard let saw = defaults.dictionary(forKey: Keys.sawStreaks) as? [String: Int] else { return [] }
        // The API leaves them out when it couldn't work them out.
        guard pals.allSatisfy({ $0.streak != nil }) else { return [] }
        sawStreaks()
        return pals.filter { ($0.streak ?? 0) > max(1, saw[$0.id] ?? 0) }.sorted { $0.streak! > $1.streak! }
    }

    private func sawStreaks() { defaults.set(pals.reduce(into: [String: Int]()) { $0[$1.id] = $1.streak ?? 0 }, forKey: Keys.sawStreaks) }

    /// Since when the app has been away, or nil while it's up.
    private var away: Date? = .distantPast
    func wentAway() { (away, isInFront, ideasAsked) = (now(), false, false) }

    /// The app came to the front. A quick look at something else in between isn't another visit.
    func opened() {
        guard isOnboarded, let away else { return }
        self.away = nil
        guard now().timeIntervalSince(away) > 300 else { return }
        telemetry.count(.opened)
        telemetry.used(.app)
    }

    /// The way into a loo. It says what people do in there, and never who.
    private func room(_ dropID: String?, _ kind: PooType = .goodOl, isPooping: Bool, returning: Bool = false) -> PlayRoom {
        PlayRoom(api: api, dropID: dropID, kind: kind, isPooping: isPooping, returning: returning, pictures: pictures, earn: { [weak self] in self?.earn($0) }) { [telemetry] event in
            telemetry.count(event)
            if event == .hadCompany { telemetry.used(.loo) }
        }
    }

    /// A notification was tapped: show its drop in the feed, or who opened your invite in My Pals.
    func open(push route: PushRoute) {
        leavePoopingOffer()
        knocking?.cancel()
        if route.kind == .ideas {
            guard isOnboarded else { return }
            tab = .me
            ideasAsked = true
            return resumeLoo()
        }
        tab = route.invite == nil ? .feed : .pals
        focusedDrop = route.dropID
        Task { if route.invite == nil { await refreshFeed() } else { await refreshPals() } }
        guard [.drop, .late].contains(route.kind), let dropID = route.dropID else {
            resumeLoo()
            return
        }
        telemetry.count(.pushTapped)
        tappedDrop = dropID
        // A pal came after you'd flushed. Whether or not they're still there, you're back in your own loo.
        if route.kind == .late { return goIn(on: dropID, counting: nil) }
        // The pal who sent it. If they've gone, `liveDropID` is somebody else in the loo they were in. If nobody is, you're in
        // theirs late. The feed is already there, so if that's shut too there's nothing to wait for or explain.
        goIn(on: dropID, or: route.liveDropID, counting: .cameIn)
    }

    /// To a pal's loo from their drop in the feed. An open Duo may have another page beside it, so this turns to the feed
    /// first, as a push does: the wheel has to be there to give up your own loo, and closes whatever sheet was on it.
    func bargeIn(on dropID: String, missed: @escaping () -> Void) {
        tab = .feed
        goIn(on: dropID, counting: .bargedIn, missed: missed)
    }

    /// From the feed to a pal's loo. Stays there if they've gone, and says `missed`. With no `event` it's back to your
    /// own, which the API counts.
    private func goIn(on dropID: String, or other: String? = nil, counting event: ProductEvent?, missed: @escaping () -> Void = {}) {
        knocking?.cancel()
        // You may well be in the same loo, so this isn't goodbye. If it's another one, the API takes you out of this one.
        visiting?.hangUp()
        let session = session
        knocking = Task {
            @MainActor func own() -> PlayRoom {
                let room = self.room(dropID, isPooping: false, returning: event == nil)
                if event != nil { room.host = feed.first { $0.id == dropID }?.from.name }
                return room
            }
            var room = own()
            let other = other == dropID ? nil : other
            var knock = await room.knock(late: other == nil)
            // Somebody may still be in the loo they were in, which beats having theirs to yourself.
            if knock != .isIn, let other {
                room = self.room(other, isPooping: false)
                knock = await room.knock(late: false)
                if knock != .isIn {
                    room = own()
                    knock = await room.knock()
                }
            }
            guard !Task.isCancelled else { return room.quit() }
            if event == .cameIn, knock != .isIn { telemetry.count(knock == .gone ? .cameTooLate : .couldntComeIn) }
            guard knock == .isIn, self.session == session, tab == .feed else {
                room.quit()
                resumeLoo()
                if knock != .isIn { missed() }
                return
            }
            visiting?.quit()
            visiting = room
            tappedDrop = dropID
            if let event { telemetry.count(event) }
            tab = .wheel
        }
    }

    // MARK: A pal's loo

    /// Your own loo, on the wheel.
    @ObservationIgnored private weak var sitting: PlayRoom?

    /// Still in there after all, whichever screen that's on.
    private func resumeLoo() {
        visiting?.resume()
        sitting?.resume()
    }

    /// Blocks somebody in a loo, known or not. They go, and you stay.
    func block(_ person: PlayPerson, in loo: String, report: Bool) async throws {
        try await api.block(seat: person.seat, loo: loo, report: report)
        guard person.name != nil else { return }
        await refreshPals()
        await refreshFeed()
    }

    /// Off a pal's screen, or no longer trying to get in.
    func leaveVisit() {
        knocking?.cancel()
        visiting?.leave()
        visiting = nil
    }

    /// A visitor went to look at something else, which may be on the way in to another loo.
    func wandered(from room: PlayRoom) { if visiting === room { visiting = nil } }

    /// Done there: back to the drop in the feed, where you can still react.
    func finishVisit() {
        guard let dropID = visiting?.dropID else { return }
        leaveVisit()
        tab = .feed
        focusedDrop = tappedDrop ?? dropID
        Task { await refreshFeed() }
    }

    /// "Me too": an ordinary drop to all your pals. In a loo it lands there, and you're in until you flush.
    func meToo(_ type: PooType, on dropID: String, live: Bool) async -> WheelScreen.Celebration {
        let room = live ? visiting : nil
        let result = await drop(type, to: .all, live: live ? dropID : nil, too: live ? nil : dropID)
        joinedIn.insert(dropID)
        if let mine = result.dropID { room?.went(type, dropID: mine) }
        let done = celebration(of: type, result, to: .all, dropID: live ? nil : result.dropID)
        // You stay in theirs, so that's where it's said.
        if let room { sayWhenItStopsWaiting(result, in: room) { [weak self] in self?.words(for: $0, to: .all) ?? "" } }
        return done
    }

    /// What the wheel shows once a drop is done. With a `dropID`, the pals who were told can come in.
    func celebration(of type: PooType, _ result: (entry: UUID, outcome: DropOutcome, dropID: String?), to audience: Audience, dropID: String?) -> WheelScreen.Celebration {
        var result = result
        // Deleted before its loo came up.
        if result.outcome == .queued, unsendable.contains(result.entry) { result.outcome = .loggedOnly(Self.deletedWords) }
        let sent = if case .sent = result.outcome { true } else { false }
        let told = result.outcome != .sent(recipients: 0)
        let room = room(told ? dropID : nil, type, isPooping: true)
        if dropID != nil { sitting = room }
        sayWhenItStopsWaiting(result, in: room) { [weak self] in self?.words(for: $0, to: audience) ?? "" }
        return WheelScreen.Celebration(type: type, message: words(for: result.outcome, to: audience) + (dropID != nil && leftBehind == dropID ? " Your words didn't fit, so they got one of ours." : "") + (sent && streak > 1 ? " 🔥 \(streak) days in a row!" : ""), sent: sent, isAlone: pals.isEmpty, room: room)
    }

    #if DEBUG
    /// Does what tapping the newest pal's drop push does, for a walk on a Mac that no push can reach.
    func tapNewestDrop() {
        guard UserDefaults.standard.bool(forKey: "PoopalzTapNewest"), let newest = feed.first(where: { !$0.mine }), newest.id != tappedDrop else { return }
        open(push: PushRoute(kind: .drop, dropID: newest.id))
    }

    /// Kim, invited by `-PoopalzSeedInvites`, joins while you're looking at another app.
    private func joinedWhileAway() async {
        guard UserDefaults.standard.bool(forKey: "PoopalzJoinsAway"), isOnboarded, !pals.contains(where: { $0.id == "pal-kim" }) else { return }
        await (api as? FakePoopalzService)?.palJoins(Pal(id: "pal-kim", name: "Kim", handle: "kim"))
    }

    /// The same for the ping about a pal who came after you'd flushed.
    func tapLatePing() async {
        guard UserDefaults.standard.bool(forKey: "PoopalzTapLate"), let visit = try? await api.waiting().last, visit.dropID != tappedDrop else { return }
        open(push: PushRoute(kind: .late, dropID: visit.dropID))
    }
    #endif

    // MARK: Push

    var pushAsked: Bool { defaults.bool(forKey: Keys.pushAsked) }

    /// Puts the question on the page when there's something to hear about: right after an invite, or when you become pals.
    /// First run names who. After that it waits under the wheel, maybe for a while, so it only says "your pals".
    private func askForPush(_ ask: PushAsk) async {
        guard !pushAsked, isOnboarded || !duoStepAsks, await permission.status() == .neverAsked else { return }
        pushAsk = isOnboarded ? .pals : ask
    }

    /// The first-run duo page greets a new pal and asks there.
    private var duoStepAsks: Bool { !pals.isEmpty }

    /// Your first drop: anyone who said "not now", or was never asked, is asked once more.
    func askForPushAfterDrop() async {
        guard !defaults.bool(forKey: Keys.pushAskedAtDrop), pushAsk == nil else { return }
        guard await permission.status() == .neverAsked else { return }
        pushAsk = .pals
    }

    /// iOS's own question, after ours. The token goes to the API as soon as it's a yes.
    func enableNotifications() async {
        skipNotifications()
        if await permission.ask() { await permission.register() }
        await checkPings()
    }

    /// Answered, either way. The second answer is the last time it's asked.
    func skipNotifications() {
        defaults.set(true, forKey: pushAsked ? Keys.pushAskedAtDrop : Keys.pushAsked)
        pushAsk = nil
    }

    /// Registers again on launch and on coming back, so a new token, or a yes in Settings, reaches the API.
    func registerForPushIfAllowed() async {
        if pushAsk != nil, await permission.status() != .neverAsked { pushAsk = nil }
        await permission.register()
        await checkPings()
    }

    /// What "Pings are off" does when it's tapped. iOS asks once, and after that only the iPhone's Settings can turn them on.
    func turnOnPings() async {
        switch pings {
        case .neverAsked: await enableNotifications()
        case .off: await permission.openSettings()
        case .broken: await permission.register()
        case .on, nil: break
        }
    }

    /// `answered`: a try to register has just ended. Only then is it counted as working or not, so an old failure isn't counted again.
    private func checkPings(answered: Bool = false) async {
        guard await learnPings(), let pings, pings == .neverAsked || pings == .off || answered else { return }
        if let event = pings.event(environment: AppConfig.apnsEnvironment) { telemetry.countOnceADay(event, at: now()) }
    }

    /// Asks the phone how pings are. It can take minutes to say, so an answer can come after one to a later question. The later
    /// one stays: it knows what they've since told iOS. False when the account it was for has gone.
    private func learnPings() async -> Bool {
        pingQuestions.asked += 1
        let (session, question) = (session, pingQuestions.asked)
        let (status, dropDown) = (await permission.status(), await permission.dropDown())
        guard account != nil, self.session == session else { return false }
        guard question > pingQuestions.answered else { return true }
        pingQuestions.answered = question
        self.dropDown = dropDown
        if dropDown != .shows { poopingLines.turnedOff() }
        settlePoopingOffer()
        pings = switch status {
        case .neverAsked: .neverAsked
        case .off: .off
        case .on: registered == false ? .broken : .on
        }
        return true
    }

    private var pingQuestions = (asked: 0, answered: 0)

    func noteRegistered(_ worked: Bool) async {
        registered = worked
        await checkPings(answered: true)
    }

    /// Apple gave this phone no token. No signal is nobody's fault.
    func didFailToRegister(_ error: any Error) {
        guard account != nil, (error as NSError).domain != NSURLErrorDomain else { return }
        Task { await noteRegistered(false) }
    }

    /// Sends the APNs token to the API. Without the aps-environment entitlement this is never called, and that's fine.
    func didRegister(deviceToken: Data) async {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        apnsToken = hex
        guard account != nil else { return }
        let session = session
        do {
            try await api.registerDevice(apnsToken: hex, environment: AppConfig.apnsEnvironment)
            guard self.session == session else { return }
            await noteRegistered(true)
        } catch PoopalzServiceError.api(let status, _, _) where status != 401 && self.session == session {
            await noteRegistered(false)
        } catch {
            // No signal, or signed out: it goes when you're back.
        }
    }

    // MARK: "pooping?"

    /// The last page of first run, which offers to set it up. Saved until it's answered, so it's still there if iOS closes Poopalz
    /// while they're in Shortcuts. It outlives `isOnboarded` turning true, because "Run it once" only works after that.
    enum PoopingOffer: String {
        /// Not shown yet.
        case new
        /// Asking for pings, or saying how to add it.
        case pings, add
        /// Back to let it run, or it has.
        case beenToShortcuts, worked
    }
    private(set) var poopingOffer: PoopingOffer? { didSet { defaults.set(poopingOffer?.rawValue, forKey: Keys.poopingOffer) } }

    /// Whether that page is what shows now.
    var offersPooping: Bool {
        guard isOnboarded, let poopingDropDown else { return false }
        return poopingDropDown.offersPooping(isNew: poopingOffer != nil, hasReadyMade: hasReadyMade)
    }

    /// Whether pings show, as that page goes by it. After a restart it's what the page went by before, until the phone says, so
    /// they're back where they were however long that takes.
    var poopingDropDown: PushPermission.DropDown? {
        if let dropDown { return dropDown }
        return switch poopingOffer {
        case .new, nil: nil
        case .pings: .neverAsked
        case .add, .beenToShortcuts, .worked: .shows
        }
    }

    /// The page hasn't shown yet, and the phone hasn't said whether pings do. It mostly takes no time, but without this the
    /// wheel or the wrong card would flash by.
    var isCheckingPoopingOffer: Bool { isOnboarded && poopingOffer != nil && poopingDropDown == nil }

    /// Nothing shows meanwhile, so it can't take long. The wheel comes instead, and the set-up is still in Settings.
    private func limitPoopingCheck() {
        guard isCheckingPoopingOffer else { return }
        let session = session
        Task {
            try? await Task.sleep(for: .seconds(3))
            if self.session == session, isCheckingPoopingOffer { poopingOffer = nil }
        }
    }

    /// Saved as they tap, because iOS can close Poopalz before it hears it has left. The page itself turns over once they're away.
    func goingToAddPooping() { if poopingOffer != nil { defaults.set(PoopingOffer.beenToShortcuts.rawValue, forKey: Keys.poopingOffer) } }

    func wentToAddPooping() { if poopingOffer != nil { poopingOffer = .beenToShortcuts } }

    /// Set up or not now: either way, on to the wheel.
    func answerPoopingOffer() { poopingOffer = nil }

    /// Not offered now is never offered, so it can't turn up over the app the day they turn pings on.
    private func settlePoopingOffer() {
        guard isOnboarded, let offer = poopingOffer, let dropDown else { return }
        guard offersPooping else { return poopingOffer = nil }
        let card: PoopingOffer = dropDown == .shows ? .add : .pings
        if offer != card, offer != .beenToShortcuts, offer != .worked { poopingOffer = card }
    }

    /// They tapped something that shows elsewhere, such as a pal's notification or the "pooping?" they've just tried. That's
    /// what they want to see, and the set-up is still in Settings. Before first run ends there's nothing to leave.
    private func leavePoopingOffer() { if isOnboarded { poopingOffer = nil } }

    /// Whether the question would drop down here, once that's known.
    private(set) var dropDown: PushPermission.DropDown?

    /// A chosen app was opened, and Shortcuts said so but not which. Nothing leaves the phone now. Once somebody opens Poopalz,
    /// how the line went joins the day's totals, never when it was asked.
    func askIfPooping() async {
        guard isOnboarded else { return }
        noteZone()
        guard await permission.dropDown() == .shows, isOnboarded else { return defaults.removeObject(forKey: Keys.ranPooping) }
        let last = defaults.object(forKey: Keys.askedPooping) as? Date
        var showed = PoopingAsk.shouldAsk(at: now(), log: log.entries, lastAsked: last, zones: zones)
        if showed {
            // Before it shows, so two apps opened together ask once.
            defaults.set(now(), forKey: Keys.askedPooping)
            poopingLines.settle(at: now())
            let line = poopingLines.next()
            showed = await permission.showPooping(line)
            if showed { poopingLines.showed(line, at: now()) } else { defaults.set(last, forKey: Keys.askedPooping) }
        }
        defaults.set(try? JSONEncoder().encode(PoopingAskRun(at: now(), showed: showed, before: last)), forKey: Keys.ranPooping)
    }

    /// The last time the shortcut ran, and which ask came before it. Saved, because iOS can close Poopalz while Shortcuts
    /// asks whether to allow it.
    private struct PoopingAskRun: Codable {
        let at: Date
        let showed: Bool
        let before: Date?
    }

    /// iOS asks once. After that, only its Settings can let it drop down.
    func letPoopingDropDown() async {
        if poopingDropDown == .neverAsked { await enableNotifications() } else { await permission.openSettings() }
    }

    /// Shows it once so they can see it. Today's ask is still to come.
    func tryPooping() async { _ = await permission.showPooping(.classic) }

    func tappedPooping(_ line: String?) { poopingLines.tapped(line) }

    func tryPoopingShortcut() { poopingRun = nil }

    /// How "Run it once" went. `quiet`: the shortcut ran, but no question showed.
    enum PoopingRun { case worked, quiet, failed }
    private(set) var poopingRun: PoopingRun?
    /// Its page says how it went. With that gone, as when iOS closed Poopalz meanwhile, a toast does.
    @ObservationIgnored var poopingPageIsUp = false { didSet { if !poopingPageIsUp { poopingRun = nil } } }
    func saidPoopingRun() { poopingRun = nil }

    /// Shortcuts comes back as soon as "Run it once" is over, so the last run is that one. iOS doesn't say whether somebody or an
    /// automation started a run, so it went by the usual rules. Where they kept it quiet it shows now, and where it showed,
    /// today's ask is given back.
    private func poopingRan(_ worked: Bool) async {
        guard isOnboarded else { return }
        let ran = defaults.data(forKey: Keys.ranPooping).flatMap { try? JSONDecoder().decode(PoopingAskRun.self, from: $0) }
        defaults.removeObject(forKey: Keys.ranPooping)
        guard worked else { return poopingRun = .failed }
        guard let ran, abs(now().timeIntervalSince(ran.at)) < 5 * 60 else { return poopingRun = .quiet }
        if ran.showed {
            defaults.set(ran.before, forKey: Keys.askedPooping)
            poopingLines.takeBack()
            poopingRun = .worked
        } else {
            let showed = await permission.showPooping(.classic)
            guard isOnboarded else { return }
            poopingRun = showed ? .worked : .quiet
        }
        if poopingRun == .worked, poopingOffer != nil { poopingOffer = .worked }
    }

    /// Which time zones this phone has been in lately, to know what time of day a poo was. Kept here and sent nowhere.
    /// They're under whoever was here, so signing back in finds them and the next person doesn't.
    private var zones: [ZoneStay] { account.flatMap { defaults.data(forKey: zonesKey($0.id)) }.flatMap { try? JSONDecoder().decode([ZoneStay].self, from: $0) } ?? [] }
    private func zonesKey(_ id: String) -> String { "\(Keys.zones).\(id)" }

    private func noteZone() {
        guard let account else { return }
        let (known, noted) = (zones, ZoneStay.noting(TimeZone.current.identifier, at: now(), in: zones))
        if noted != known { defaults.set(try? JSONEncoder().encode(noted), forKey: zonesKey(account.id)) }
    }

    // MARK: Opening

    /// True from when the app comes to the front until it goes to the background. Shortcuts, Siri and a reaction under a
    /// notification start it without anybody opening it, and until somebody does it has nothing to fetch or register.
    private(set) var isInFront = false
    private var hasBeenInFront = false

    /// Somebody opened the app, or came back to it.
    func cameToFront() async {
        isInFront = true
        #if DEBUG
        if hasBeenInFront { await joinedWhileAway() }
        #endif
        if !hasBeenInFront {
            hasBeenInFront = true
            telemetry.start()
            // Whoever is signed in needs it only to look for pals, and that gets it ready itself.
            if tokens.token() == nil { realApp?.prepare() }
            // iOS kept its copies, unless the app was swiped away.
            handOver?(queue.items)
            Task { await resumeInvite() }
        }
        opened()
        Task { await forgetDeletedAccounts() }
        // They may have changed it in the iPhone's Settings, also before first run ends.
        limitPoopingCheck()
        if poopingOffer != nil { _ = await learnPings() }
        guard isOnboarded else { return }
        noteZone()
        poopingLines.settle(at: now())
        telemetry.sendKept()
        Task {
            await findIdeas()
            // Something new that's on the wheel now has been seen, so another look would take it down in front of you.
            if ideas?.page?.new == nil { await ideas?.refresh() }
        }
        await registerForPushIfAllowed()
        // Pings may have just turned out to be off.
        telemetry.sendKept()
        await flushOutbox(force: true)
        await refreshFeed()
        #if DEBUG
        tapNewestDrop()
        await tapLatePing()
        #endif
        await refreshPals()
        await syncLog()
        await syncBowl()
    }

    // MARK: Errors

    /// `id` and `session` are who the call was for: the answer to someone who has since signed out says nothing about
    /// whoever is here now, even if it's them again.
    private func noteFailure(_ error: any Error, for id: String?, in session: Int) {
        guard account?.id == id, self.session == session else { return }
        if let error = error as? PoopalzServiceError {
            if error == .unreachable { offline = true }
            // This phone was signed out, or the account is gone: keep everything and ask to sign in again, unless the
            // server says it's gone.
            if case .api(401, _, _) = error {
                tokens.setToken(nil)
                // Without an account it's a sign-up being turned down, and the same person tries again.
                if account != nil { realApp?.startOver() }
                forgetAccount()
                Task { await forgetDeletedAccounts() }
            }
        }
    }

    // MARK: Demo

    /// `-PoopalzNow 2026-12-28T12:00:00Z` starts a fake run's clock there, for what only shows at some times of the year.
    private static func fakeNow() -> () -> Date {
        guard let start = UserDefaults.standard.string(forKey: "PoopalzNow").flatMap({ try? Date($0, strategy: .iso8601) }) else { return Date.init }
        let ahead = start.timeIntervalSinceNow
        return { Date(timeIntervalSinceNow: ahead) }
    }

    /// A few weeks of drops, for screenshots.
    func seedDemoLog() {
        guard log.entries.isEmpty else { return }
        let types: [PooType] = [.goodOl, .perfect, .coffee, .goodOl, .stanky, .giant, .goodOl, .beer, .perfect, .spicy, .goodOl, .gassy]
        let start = now()
        var demo = GutLog()
        for day in 1..<30 {
            let type = types[day % types.count]
            let bristol: BristolType? = day % 3 == 0 ? (day % 2 == 0 ? .four : .three) : nil
            demo.add(GutLogEntry(type: type, at: start.addingTimeInterval(-Double(day) * 86_400 + 3600), bristol: bristol))
        }
        // London, mostly, and a trip to Paris.
        for (index, entry) in demo.entries.enumerated() { demo.setSpot(index % 6 == 0 ? [48.86, 2.35] : index % 3 == 0 ? [51.45, -0.10] : [51.51, -0.13], on: entry.id) }
        demo.add(GutLogEntry(type: .watery, at: start.addingTimeInterval(-3 * 3600), bristol: .seven))
        changeLog { [demo] log in demo.entries.forEach { log.add($0) } }
    }
}

/// A row in the feed: a drop, or a pal who joined you.
enum FeedEntry: Identifiable, Equatable {
    case drop(FeedItem)
    case joined(Pal, at: Date)

    var id: String {
        switch self {
        case .drop(let item): item.id
        case .joined(let pal, _): "joined-\(pal.id)"
        }
    }

    var at: Date {
        switch self {
        case .drop(let item): item.at
        case .joined(_, let at): at
        }
    }
}
