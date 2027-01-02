import CryptoKit
import Foundation

/// An in-memory Poopalz API for tests, previews and UI tests. Behaves like the contract: tokens, pals by invite
/// code, drops into a feed, reactions.
public actor FakePoopalzService: PoopalzService {
    public struct Seed: Sendable {
        public var pals: [Pal]
        public var feed: [FeedItem]
        /// Invite codes that resolve to a pal when added.
        public var invites: [String: Pal]
        /// People asking to be your pal.
        public var requests: [Pal] = []
        public var suggestions: [Suggestion] = []
        /// Invites you've already made, and people you've already asked.
        public var made: [Invite] = []
        public var asked: [Pal] = []
        /// People already here, by email or number.
        public var here: [String: Pal] = [:]

        public init(pals: [Pal] = [], feed: [FeedItem] = [], invites: [String: Pal] = [:]) {
            self.pals = pals
            self.feed = feed
            self.invites = invites
        }

        /// A friendly crowd for screenshots and previews.
        public static func crowd(now: Date = Date()) -> Seed {
            let felix = Pal(id: "pal-felix", name: "Felix", handle: "felixflushes", streak: 6, best: 12)
            let maya = Pal(id: "pal-maya", name: "Maya", handle: "mayadays", streak: 0, best: 5)
            let theo = Pal(id: "pal-theo", name: "Theo", handle: "theot")
            let feed = [
                FeedItem(id: "d1", from: PersonRef(id: felix.id, name: felix.name, handle: felix.handle), type: .stanky,
                         at: now.addingTimeInterval(-6 * 60), mine: false,
                         reactions: [Reaction(from: PersonRef(id: maya.id, name: maya.name), emoji: "🤢", at: now.addingTimeInterval(-5 * 60)),
                                     Reaction(from: PersonRef(id: theo.id, name: theo.name), emoji: "😂", at: now.addingTimeInterval(-4 * 60))]),
                FeedItem(id: "d2", from: PersonRef(id: maya.id, name: maya.name, handle: maya.handle), type: .perfect,
                         at: now.addingTimeInterval(-52 * 60), mine: false,
                         reactions: [Reaction(from: PersonRef(id: felix.id, name: felix.name), emoji: "🙌", at: now.addingTimeInterval(-50 * 60)),
                                     Reaction(from: PersonRef(id: theo.id, name: theo.name), emoji: "🙌", at: now.addingTimeInterval(-49 * 60)),
                                     Reaction(from: PersonRef(id: theo.id, name: theo.name), emoji: "💪", at: now.addingTimeInterval(-48 * 60))],
                         words: "Ten out of ten. I'd like to thank the porridge."),
                FeedItem(id: "d3", from: PersonRef(id: theo.id, name: theo.name, handle: theo.handle), type: .coffee,
                         at: now.addingTimeInterval(-3 * 3600), mine: false, reactions: []),
            ]
            var seed = Seed(pals: [felix, maya, theo], feed: feed,
                            invites: ["nina4242": Pal(id: "pal-nina", name: "Nina", handle: "nina")])
            seed.requests = [Pal(id: "pal-dana", name: "Dana", handle: "danaflush")]
            seed.suggestions = [Suggestion(id: "pal-lee", name: "Lee", handle: "leewhiz", via: "Felix")]
            // The simulator's own contact, so a UI test can find someone.
            seed.here = ["+15555648583": Pal(id: "pal-kate", name: "Kate", handle: "kateb")]
            return seed
        }
    }

    private var account: Account? { didSet { signedInID.setToken(account?.id) } }
    /// Who is signed in, for asking without waiting.
    private nonisolated let signedInID = MemoryTokenStore()
    private var palList: [Pal]
    private var items: [FeedItem]
    private let invites: [String: Pal]
    private var requests: [Pal]
    private var made: [Invite]
    private var asked: [Pal]
    /// Each account's locked log, by its id. One saved before there's an account goes to the first one made.
    private var logs: [String: LockedLog] = [:]
    private var lastVersion = 0
    /// The locked log of whoever is signed in.
    public var lockedLog: LockedLog? { lockedLog(of: account?.id ?? "") }
    public func lockedLog(of id: String) -> LockedLog? { logs[id] }
    public func setLockedLog(_ log: LockedLog?) { logs[account?.id ?? ""] = log }
    private var suggestions: [Suggestion]
    private let here: [String: Pal]
    private var nextID = 100
    public private(set) var devices: [String] = []
    /// Drops by client id, so a retry returns the original (as the API's clientId does).
    private var byClientID: [String: Drop] = [:]
    /// What each 🚨 that landed is now.
    private var byDropID: [String: Drop] = [:]
    /// Who sent each. The API gives a repeat back only to the account that has it.
    private var senders: [String: String] = [:]
    /// How many drops were actually made (retries excluded).
    public private(set) var dropsMade = 0
    /// For each drop made, the one whose loo it was sent from, if any.
    public private(set) var dropsMadeLive: [String?] = []
    /// The pals' drops whose senders are in their loos now.
    public private(set) var live: Set<String> = []
    public func setLive(_ ids: Set<String>) { live = ids }
    /// How many are in your loo, for screenshots: people arrive a moment after you do, and each throws a few.
    /// `watching`: the first one has only come to look.
    public func setCrowd(_ many: Int, watching: Bool = false) { (crowd, looks) = (many, watching) }
    private var (crowd, looks) = (1, false)
    /// What another phone of yours does a moment after you sit down with a 🚨, for a walk with only one phone.
    public enum Elsewhere: String, Sendable { case lands, falseAlarm }
    public func setElsewhere(_ what: Elsewhere) { elsewhere = what }
    private var elsewhere: Elsewhere?
    /// Every line opened, newest last, for a test to be the other phones on.
    public private(set) var lines: [FakeLine] = []
    /// Fails this many next drop sends as unreachable, then works.
    public var failNextDrops = 0

    private var dropError = PoopalzServiceError.unreachable

    public func setFailNextDrops(_ count: Int, with error: PoopalzServiceError = .unreachable) { (failNextDrops, dropError) = (count, error) }
    /// When true, every call fails as if offline.
    public var offline = false

    /// `holdingReads`: who you are, your pals and the feed don't answer until ``letReadsGo()``.
    public init(seed: Seed = Seed(), account: Account? = nil, holdingReads: Bool = false) {
        self.holdingReads = holdingReads
        self.palList = seed.pals
        self.items = seed.feed
        self.invites = seed.invites
        requests = seed.requests
        (made, asked) = (seed.made, seed.asked)
        suggestions = seed.suggestions
        here = seed.here
        self.account = account
        signedInID.setToken(account?.id)
        // Whoever signs up after this account is deleted mustn't get its id.
        if let made = account?.id.split(separator: "-").last.flatMap({ Int($0) }) { nextID = max(nextID, made) }
    }

    /// Handles somebody else has.
    public static let takenHandles: Set<String> = ["ari", "felixflushes", "mayadays", "theot", "nina"]

    /// Someone accepts your invite, as when a pal joins from your link.
    public func palJoins(_ pal: Pal) {
        if let waiting = made.firstIndex(where: { $0.joinedId == nil }) { made[waiting].joinedId = pal.id }
        var pal = pal
        pal.since = Date()
        palList.append(pal)
    }

    public func setOffline(_ offline: Bool) { self.offline = offline }

    private var losesProfileAnswer = false
    /// The next new account or profile change is saved, and the phone never hears. `holdAnswers` keeps it waiting first.
    public func loseNextProfileAnswer() { losesProfileAnswer = true }
    private func answerProfile() async throws -> Account {
        guard losesProfileAnswer else { return account! }
        losesProfileAnswer = false
        await answer()
        throw PoopalzServiceError.unreachable
    }

    /// Signs someone else in, as when the phone's token changes hands.
    public func setAccount(_ account: Account?) { self.account = account }

    private var gone: Set<String> = []

    /// Someone deletes their account on another phone.
    public func deleteElsewhere(_ id: String) {
        gone.insert(id)
        logs[id] = nil
        if account?.id == id { account = nil }
    }

    public func accountExists(id: String) async throws -> Bool {
        try check(signedIn: false)
        let exists = !gone.contains(id)
        await answer()
        return exists
    }

    private var holding = false
    private var held: [CheckedContinuation<Void, Never>] = []
    /// How many calls are waiting for their answer.
    public var heldCount: Int { held.count }

    /// Holds the answers to new and failing drops, invites, who an invite is from, adding them, and findable until it's turned off, as on a slow connection.
    public func holdAnswers(_ on: Bool) {
        holding = on
        guard !on else { return }
        for answer in held { answer.resume() }
        held = []
    }

    /// Gives the answer held longest, and goes on holding the rest.
    public func answerOne() { if !held.isEmpty { held.removeFirst().resume() } }

    /// From now on nothing more is held. What already is stays held.
    public func holdNoMoreAnswers() { holding = false }

    private var holdingBackups = false
    private var heldBackups: [CheckedContinuation<Void, Never>] = []
    public var heldBackupCount: Int { heldBackups.count }

    /// Holds the answers to reading the locked log, and saves on their way in, until it's turned off or `limit` is up, so a test
    /// that waits for one fails instead of hanging. A busy Mac can stop every test for most of a minute, so the limit is far longer (#471).
    public func holdBackups(_ on: Bool, limit: Duration = .seconds(300)) {
        holdingBackups = on
        guard on else { return letBackupsGo() }
        Task {
            try? await Task.sleep(for: limit)
            holdBackups(false)
        }
    }

    /// From now on nothing more is held. What already is stays held.
    public func holdNoMoreBackups() { holdingBackups = false }

    public func letBackupsGo() {
        for answer in heldBackups { answer.resume() }
        heldBackups = []
    }

    public enum LogChange: Sendable { case save, delete }
    private var holdingNext: LogChange?
    private var heldLanded: CheckedContinuation<Void, Never>?
    public var isHoldingLanded: Bool { heldLanded != nil }

    /// Holds the answer to the next save or delete of the locked log once it has landed.
    public func holdNext(_ change: LogChange) { holdingNext = change }

    public func letLandedGo() {
        holdingNext = nil
        heldLanded?.resume()
        heldLanded = nil
    }

    private func answerLanded(_ change: LogChange) async {
        guard holdingNext == change else { return }
        holdingNext = nil
        await withCheckedContinuation { heldLanded = $0 }
    }

    private func answerBackup() async { if holdingBackups { await withCheckedContinuation { heldBackups.append($0) } } }

    private var holdingReads: Bool
    private var heldReads: [CheckedContinuation<Void, Never>] = []

    /// Lets the held reads answer, and holds no more. Returns how many were waiting.
    @discardableResult
    public func letReadsGo() -> Int {
        defer { heldReads = [] }
        holdingReads = false
        for read in heldReads { read.resume() }
        return heldReads.count
    }

    /// Returns once a read is waiting, or at once when none are held.
    public func untilReadHeld() async {
        while holdingReads, heldReads.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private func read() async { if holdingReads { await withCheckedContinuation { heldReads.append($0) } } }

    private func answer() async { if holding { await withCheckedContinuation { held.append($0) } } }

    /// The app closed before these answers came, so nothing ever hears them.
    public func loseAnswers() {
        lost += held
        (held, holding) = ([], false)
    }
    private var lost: [CheckedContinuation<Void, Never>] = []

    /// How many requests of any kind have come in.
    public private(set) var requestCount = 0

    private func check(signedIn: Bool = true) throws {
        requestCount += 1
        if offline { throw PoopalzServiceError.unreachable }
        if signedIn, account == nil { throw PoopalzServiceError.api(status: 401, code: "unauthorized", message: "Sign in first.") }
    }

    private func makeID(_ prefix: String) -> String {
        nextID += 1
        return "\(prefix)-\(nextID)"
    }

    /// The code every sign-in is sent.
    public static let code = "123456"
    /// What to do with a sign-in link instead of emailing it.
    private var onLink: (@Sendable (URL) -> Void)?
    private var challenges: [String] = []
    private var lastAddress = ""
    /// Everything counted so far.
    public private(set) var counted: [ProductEvent] = []

    public func onLink(_ open: @escaping @Sendable (URL) -> Void) { onLink = open }

    public func signIn(_ signIn: SignIn) async throws -> SignInResult {
        try check(signedIn: false)
        func sentHere(_ verifier: String) -> Bool { challenges.contains(SHA256.hash(data: Data(verifier.utf8)).map { String(format: "%02x", $0) }.joined()) }
        if case .code(let code, let verifier) = signIn, code != Self.code || !sentHere(verifier) {
            throw PoopalzServiceError.api(status: 401, code: "wrong_code", message: "That code didn't work. Check it, or send a new one.")
        }
        if case .link(_, let verifier) = signIn, !sentHere(verifier) {
            throw PoopalzServiceError.api(status: 401, code: "proof_expired", message: "That link is used up, or it was for another phone. Ask for a new one here.")
        }
        guard account != nil else {
            if case .apple = signIn { return .isNew(proof: "fake-proof") }
            return .isNew(proof: "fake-proof", foundBy: [way])
        }
        if case .apple = signIn { account!.signIns = ["apple"] } else { account!.signIns = [way] }
        return .signedIn(account!)
    }

    /// What the last code went to.
    private var way: String { lastAddress.isEmpty || lastAddress.contains("@") ? "email" : "phone" }

    public func sendSignInCode(to address: String, challenge: String) async throws {
        try check(signedIn: false)
        challenges.append(challenge)
        lastAddress = address
        // A text has no link in it yet.
        guard address.contains("@") else { return }
        onLink?(URL(string: "https://poopalz.com/signin#\(String(repeating: "a", count: 43))")!)
    }

    public func signOut(apnsToken: String?) async throws { try check() }

    public func count(_ event: ProductEvent, build: String) async throws {
        requestCount += 1
        if offline { throw PoopalzServiceError.unreachable }
        counted.append(event)
    }

    public func sendDiagnostic(_ report: Data) async -> Int? {
        requestCount += 1
        return offline ? nil : 202
    }

    private var failNextFindable = 0
    /// The next few tries at letting pals find someone don't work. Joining goes on without it, as on the server.
    public func setFailNextFindable(_ count: Int) { failNextFindable = count }

    private var holdsNextFindable = false
    /// The next change to whether pals can find you waits on its way in, until `answerOne`. Later ones don't.
    public func holdNextFindable() { holdsNextFindable = true }

    public func createAccount(name: String, handle: String, proof: String, findable asked: Bool = false) async throws -> Account {
        try check(signedIn: false)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw PoopalzServiceError.api(status: 400, code: "invalid_name", message: "Pick a name first.") }
        // Making an account uses the sign-in up.
        guard account == nil else { throw PoopalzServiceError.api(status: 401, code: "proof_expired", message: "You already have an account. Sign in again to open it.") }
        try checkFree(handle)
        let findable = asked && failNextFindable == 0
        if asked, !findable { failNextFindable -= 1 }
        let created = Account(id: makeID("me"), token: "fake-token", name: trimmed, handle: handle, inviteCode: "pal\(nextID % 100)", signIns: [way], findable: findable, byPhone: findable && way == "phone",
                              ideasCode: Self.ideasCode(), ideasPings: true)
        account = created
        if let waiting = logs.removeValue(forKey: "") { logs[created.id] = waiting }
        return try await answerProfile()
    }

    public func me() async throws -> Account {
        await read()
        try check()
        if account!.ideasCode == nil { account!.ideasCode = Self.ideasCode() }
        if account!.ideasPings == nil { account!.ideasPings = true }
        return account!
    }

    private static func ideasCode() -> String { (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased() }

    private func checkFree(_ handle: String) throws {
        if let problem = Handle.problem(handle) { throw PoopalzServiceError.api(status: 400, code: "invalid_handle", message: problem) }
        if Self.takenHandles.contains(handle), handle != account?.handle {
            throw PoopalzServiceError.api(status: 409, code: "handle_taken", message: "@\(handle) is taken.")
        }
    }

    public func checkHandle(_ handle: String) async throws -> HandleCheck {
        try check(signedIn: false)
        // Nobody signs in to ask, so your own is taken too.
        if handle == account?.handle { return HandleCheck(available: false, reason: "@\(handle) is taken.", suggestion: "\(handle)2") }
        do { try checkFree(handle) } catch PoopalzServiceError.api(_, let code, let message) {
            return HandleCheck(available: false, reason: message, suggestion: code == "handle_taken" ? "\(handle)2" : nil)
        }
        return HandleCheck(available: true)
    }

    public func inviter(code: String) async throws -> Inviter {
        try check(signedIn: false)
        await answer()
        guard let pal = invites[code.lowercased()] else {
            throw PoopalzServiceError.api(status: 404, code: "invite_not_found", message: "No pal has that invite code.")
        }
        return Inviter(name: pal.name, handle: pal.handle ?? "pal")
    }

    public func updateMe(name: String, handle: String?) async throws -> Account {
        try check()
        if let handle {
            try checkFree(handle)
            account!.handle = handle
        }
        account!.name = name
        return try await answerProfile()
    }

    public func deleteMe() async throws {
        try check()
        deleteElsewhere(account!.id)
        palList = []
        items = []
    }

    public func registerDevice(apnsToken: String, environment: String) async throws {
        try check()
        devices.append(apnsToken)
    }

    public func addPal(inviteCode: String) async throws -> Pal {
        try check()
        await answer()
        if inviteCode.lowercased() == account?.inviteCode { throw PoopalzServiceError.api(status: 400, code: "self", message: "That's your own code, silly.") }
        guard var pal = invites[inviteCode.lowercased()] else {
            throw PoopalzServiceError.api(status: 404, code: "invite_not_found", message: "No pal has that invite code.")
        }
        pal.since = Date()
        if !palList.contains(where: { $0.id == pal.id }) { palList.append(pal) }
        return pal
    }

    /// Someone's locked log, as their own token reaches it. The token still works once they've signed out, as it does
    /// when the server never heard.
    private struct Session: LockedLogService {
        let api: FakePoopalzService
        let id: String?

        func backedUpLog() async throws -> LockedLog? { try await api.backedUpLog(of: id) }
        func backUpLog(_ blob: String, keyID: String, base: Int) async throws -> Int { try await api.backUpLog(blob, keyID: keyID, base: base, of: id) }
        func replaceBackedUpLog(version: Int, with blob: String, keyID: String) async throws -> Int { try await api.replaceBackedUpLog(version: version, with: blob, keyID: keyID, of: id) }
        func deleteBackedUpLog(version: Int) async throws { try await api.deleteBackedUpLog(version: version, of: id) }
        func bowlKeys() async throws -> BowlKeys { try await api.bowlKeys(of: id) }
        func addBowlKey(_ key: String) async throws { try await api.addBowlKey(key, of: id) }
        func show(_ locked: [String: [String: String]], of dropID: String) async throws -> [String] { try await api.show(locked, of: dropID, by: id) }
    }

    public nonisolated func lockedLogOfThisSession() -> any LockedLogService { Session(api: self, id: signedInID.token()) }
    public func backedUpLog() async throws -> LockedLog? { try await backedUpLog(of: account?.id) }
    public func backUpLog(_ blob: String, keyID: String, base: Int) async throws -> Int { try await backUpLog(blob, keyID: keyID, base: base, of: account?.id) }
    public func replaceBackedUpLog(version: Int, with blob: String, keyID: String) async throws -> Int { try await replaceBackedUpLog(version: version, with: blob, keyID: keyID, of: account?.id) }
    public func deleteBackedUpLog(version: Int) async throws { try await deleteBackedUpLog(version: version, of: account?.id) }

    public func bowlKeys() async throws -> BowlKeys { try await bowlKeys(of: account?.id) }
    public func addBowlKey(_ key: String) async throws { try await addBowlKey(key, of: account?.id) }
    public func show(_ locked: [String: [String: String]], of dropID: String) async throws -> [String] { try await show(locked, of: dropID, by: account?.id) }

    private var myBowlKeys: [String: [String]] = [:]
    /// The pals whose app has an inner bowl.
    private var palsKeys: [String: BowlSeal.Private] = [:]
    /// What each drop's pals can see of it now, opened with their keys.
    public private(set) var shown: [String: [String: ShownDetails]] = [:]
    private var showing: [String: ShownDetails] = [:]
    /// Who heard about a drop that didn't go to everybody.
    private var told: [String: Set<String>] = [:]

    /// These pals update to an app with an inner bowl.
    public func setBowl(_ pals: [String]) { for id in pals { palsKeys[id] = BowlSeal.Private() } }

    /// A pal shows you how one of theirs went.
    public func palShows(_ details: ShownDetails, of dropID: String) { showing[dropID] = details }

    private func bowlKeys(of id: String?) throws -> BowlKeys {
        let id = try signedIn(id)
        return BowlKeys(mine: myBowlKeys[id] ?? [], pals: palsKeys.mapValues { [$0.publicKey.rawRepresentation.base64URL] })
    }

    private func addBowlKey(_ key: String, of id: String?) throws { try myBowlKeys[signedIn(id), default: []].append(key) }

    private func show(_ locked: [String: [String: String]], of dropID: String, by id: String?) throws -> [String] {
        let id = try signedIn(id)
        var seen: [String: ShownDetails] = [:]
        for (pal, blobs) in locked where told[dropID]?.contains(pal) != false {
            guard let key = palsKeys[pal], let blob = blobs[BowlSeal.keyID(key.publicKey)] else { continue }
            seen[pal] = try BowlSeal.open(blob, with: key, from: id, to: pal, drop: dropID)
        }
        shown[dropID] = seen
        return seen.keys.sorted()
    }

    private func signedIn(_ id: String?) throws -> String {
        try check(signedIn: false)
        guard let id, !gone.contains(id) else { throw PoopalzServiceError.api(status: 401, code: "unauthorized", message: "Sign in first.") }
        return id
    }

    private func backedUpLog(of id: String?) async throws -> LockedLog? {
        let log = try logs[signedIn(id)]
        await answerBackup()
        return log
    }

    private func backUpLog(_ blob: String, keyID: String, base: Int, of id: String?) async throws -> Int {
        let id = try signedIn(id)
        await answerBackup()
        guard base == logs[id]?.version ?? 0, keyID == logs[id]?.keyId ?? keyID else { throw Self.conflict }
        // As on the server, a first version is one no other log has had.
        if base == 0 { lastVersion += 1000 }
        let version = base == 0 ? lastVersion : base + 1
        logs[id] = LockedLog(version: version, keyId: keyID, blob: blob)
        await answerLanded(.save)
        return version
    }

    private func replaceBackedUpLog(version: Int, with blob: String, keyID: String, of id: String?) async throws -> Int {
        let id = try signedIn(id)
        await answerBackup()
        let trouble = startOverTrouble
        startOverTrouble = nil
        if trouble == .neverArrives { throw PoopalzServiceError.unreachable }
        if trouble == .landsLate {
            lateStartOver = (id, version, LockedLog(version: version + 1, keyId: keyID, blob: blob))
            throw PoopalzServiceError.unreachable
        }
        guard logs[id]?.version == version else { throw Self.conflict }
        logs[id] = LockedLog(version: version + 1, keyId: keyID, blob: blob)
        if trouble == .signalGone { offline = true }
        if trouble != nil { throw PoopalzServiceError.unreachable }
        return version + 1
    }

    private func deleteBackedUpLog(version: Int, of id: String?) async throws {
        let id = try signedIn(id)
        guard logs[id] == nil || logs[id]?.version == version else { throw Self.conflict }
        logs[id] = nil
        await answerLanded(.delete)
        if losesNextDelete {
            losesNextDelete = false
            throw PoopalzServiceError.unreachable
        }
    }

    public enum StartOverTrouble: Sendable {
        case neverArrives
        /// The phone gives up waiting, and it lands at `landLateStartOver()`.
        case landsLate
        /// It lands, and the phone never hears. With `signalGone` the phone is offline after it.
        case replyLost, signalGone
    }

    private var losesNextDelete = false
    /// The next time a backup is deleted it goes, and the phone never hears.
    public func loseNextDeletesAnswer() { losesNextDelete = true }

    private var startOverTrouble: StartOverTrouble?
    /// What goes wrong the next time a backup is started over.
    public func failNextStartOver(_ trouble: StartOverTrouble) { startOverTrouble = trouble }

    private var lateStartOver: (id: String, losing: Int, log: LockedLog)?
    public func landLateStartOver() {
        if let late = lateStartOver, logs[late.id]?.version == late.losing { logs[late.id] = late.log }
        lateStartOver = nil
    }

    private static let conflict = PoopalzServiceError.api(status: 409, code: "log_conflict", message: "Another phone saved this log first. Read it again.")

    public func pals() async throws -> PalList {
        await read()
        try check()
        return PalList(pals: palList.map { pal in
            var pal = pal
            pal.streak = pal.streak ?? 0
            return pal
        }, requests: requests, invites: made, asked: asked, suggestions: suggestions)
    }

    public func findPals(_ contacts: [String]) async throws -> [FoundPal] {
        try check()
        return contacts.compactMap { contact in
            here[contact.lowercased()].map { FoundPal(hash: EmailHash.of(contact), id: $0.id, name: $0.name, handle: $0.handle ?? "") }
        }
    }

    public func setIdeasPings(_ on: Bool) async throws -> Account {
        try check()
        account!.ideasPings = on
        return account!
    }

    public func ideasAddress() async throws -> String? {
        try check()
        return account!.ideasPings != false && !devices.isEmpty ? "news-of-\(account!.id)" : nil
    }

    public func forgetDevice(apnsToken: String) async throws {
        try check()
        devices.removeAll { $0 == apnsToken }
    }

    public func setFindable(_ on: Bool) async throws -> Account {
        try check()
        if failNextFindable > 0 {
            failNextFindable -= 1
            throw PoopalzServiceError.api(status: 500, code: "internal", message: "Something went wrong.")
        }
        if holdsNextFindable {
            holdsNextFindable = false
            await withCheckedContinuation { held.append($0) }
            try check()
        }
        account!.findable = on
        account!.byPhone = on && account!.signIns?.contains("phone") == true
        let mine = account!
        await answer()
        return mine
    }

    public func hideSuggestion(id: String) async throws {
        try check()
        suggestions.removeAll { $0.id == id }
    }

    /// Who each texted invite went to, by its code.
    public private(set) var invitesSent: [String: [String?]] = [:]

    public func inviteSent(code: String, number: String?, email: String?) async throws {
        try check()
        invitesSent[code] = [number, email]
    }

    public func createInvite() async throws -> Invite {
        try check()
        made.insert(Invite(code: makeID("invite").replacingOccurrences(of: "-", with: ""), at: Date()), at: 0)
        let invite = made[0]
        await answer()
        return invite
    }

    public func cancelInvite(code: String) async throws {
        try check()
        made.removeAll { $0.code == code }
    }

    public func newInviteCode() async throws -> Account {
        try check()
        account!.inviteCode = makeID("code").replacingOccurrences(of: "-", with: "")
        return account!
    }

    public func askPal(handle: String) async throws -> Pal? {
        try check()
        if let asker = requests.first(where: { $0.handle == handle }) {
            try await answerRequest(id: asker.id, yes: true)
            return asker
        }
        suggestions.removeAll { $0.handle == handle }
        guard Self.takenHandles.contains(handle) || here.values.contains(where: { $0.handle == handle }) || handle == "leewhiz" else { throw PoopalzServiceError.api(status: 404, code: "pal_not_found", message: "Nobody has that handle.") }
        let pal = here.values.first { $0.handle == handle }
        asked.insert(Pal(id: pal?.id ?? "pal-\(handle)", name: pal?.name ?? handle.capitalized, handle: handle, since: Date()), at: 0)
        return nil
    }

    public func answerRequest(id: String, yes: Bool) async throws {
        try check()
        guard let index = requests.firstIndex(where: { $0.id == id }) else { return }
        var pal = requests.remove(at: index)
        pal.since = Date()
        if yes { palList.append(pal) }
    }

    public func mutePal(id: String, _ on: Bool) async throws {
        try check()
        if let i = palList.firstIndex(where: { $0.id == id }) { palList[i].muted = on }
    }

    public func removePal(id: String) async throws {
        try check()
        palList.removeAll { $0.id == id }
        items.removeAll { $0.from.id == id }
    }

    public private(set) var reportedDrops: [String] = []
    public private(set) var reportedPictures: [String] = []
    public func block(id: String, report: Bool, drop: String?, picture: String?) async throws {
        if let picture { reportedPictures.append(picture) }
        if let drop { reportedDrops.append(drop) }
        try await removePal(id: id)
    }

    public private(set) var blockedSeats: [String] = []
    public func block(seat: Int, loo: String, report: Bool) async throws {
        try check()
        blockedSeats.append("\(loo) \(seat)")
    }

    public private(set) var sentTo: [Audience] = []
    public func sendDrop(type: PooType, to audience: Audience, clientID: String?, at: Date?, live: String?, too: String?, loo: Company?, says: Says, brewed: String?) async throws -> Drop {
        var brewed = brewed
        try check()
        if failNextDrops > 0 {
            failNextDrops -= 1
            let error = dropError
            await answer()
            throw error
        }
        if let clientID, deletedKeys.contains(clientID) { throw PoopalzServiceError.api(status: 410, code: "drop_deleted", message: "You deleted that one.") }
        if let clientID, let existing = byClientID[clientID], senders[clientID] == account?.id {
            // As the API does: what a 🚨 turned out to be has its key, and lands it. Anything else is a repeat.
            guard let now = items.first(where: { $0.id == existing.id }), now.type == .warning, type != .warning else { return byDropID[existing.id] ?? existing }
            brewed = existing.id
        }
        if let at, at < Date().addingTimeInterval(-86_400) {
            throw PoopalzServiceError.api(status: 400, code: "stale_drop", message: "That drop is more than a day old.")
        }
        dropsMade += 1
        dropsMadeLive.append(live)
        sentTo.append(audience)
        if let item = items.first(where: { $0.id == live ?? too }) { answer(item) }
        let words = refusesWords ? nil : says.words
        let ourLine = words == nil ? Says.line(says.line ?? 0, for: type, name: account!.name) : nil
        let recipients: Int
        switch audience {
        case .all: recipients = palList.count
        case .pals(let ids): recipients = ids.filter { id in palList.contains { $0.id == id } }.count
        }
        if let brewed, let index = items.firstIndex(where: { $0.id == brewed && $0.mine && $0.type == .warning }) {
            items[index].type = type
            items[index].words = words ?? items[index].words
            items[index].ourLine = items[index].words == nil ? ourLine : nil
            // Everybody told of it, then and now.
            var picked = Set(palList.map(\.id))
            if case .pals(let ids) = audience { picked.formIntersection(ids) }
            let everybody = (told[brewed] ?? Set(palList.map(\.id))).union(picked)
            let drop = Drop(id: brewed, type: type, at: items[index].at, recipientCount: everybody.count, words: items[index].words, ourLine: items[index].ourLine)
            byDropID[brewed] = drop
            if let clientID { (byClientID[clientID], senders[clientID]) = (drop, account?.id) }
            await answer()
            return drop
        }
        let drop = Drop(id: makeID("drop"), type: type, at: min(at ?? Date(), Date()), recipientCount: recipients, words: words, ourLine: ourLine)
        said.append(says)
        if case .pals(let ids) = audience { told[drop.id] = Set(ids) }
        if let clientID { (byClientID[clientID], senders[clientID]) = (drop, account?.id) }
        let me = account!
        items.insert(FeedItem(id: drop.id, from: PersonRef(id: me.id, name: me.name, handle: me.handle), type: type, at: drop.at, mine: true, words: words, ourLine: ourLine), at: 0)
        await answer()
        // As URLSession does when the task that's waiting is cancelled.
        if Task.isCancelled { throw PoopalzServiceError.unreachable }
        return drop
    }

    private var refusesWords = false
    public func setRefusesWords(_ refuses: Bool) { refusesWords = refuses }
    /// What each drop said.
    public private(set) var said: [Says] = []
    /// Which loo each `play` asked to come back to.
    public private(set) var backs: [String?] = []
    public private(set) var stopped: [String] = []
    public func stopPlaying(dropID: String) async throws {
        try check()
        stopped.append(dropID)
    }

    /// Pals' drops whose loo is empty and can still be gone in to.
    private var flushed: Set<String> = []
    public func setFlushed(_ ids: Set<String>) { flushed = ids }
    /// Whether each `play` was coming back to see who came.
    public private(set) var returns: [Bool] = []
    private var visits: [LateVisit] = []
    public func setWaiting(_ visits: [LateVisit]) { self.visits = visits }
    public private(set) var seen: [LateVisit] = []
    private var seenErrors: [PoopalzServiceError] = []
    public func setSeenErrors(_ errors: [PoopalzServiceError]) { seenErrors = errors }

    public func waiting() async throws -> [LateVisit] {
        try check()
        return visits
    }

    public func seen(_ visits: [LateVisit]) async throws {
        try check()
        if !seenErrors.isEmpty { throw seenErrors.removeFirst() }
        seen += visits
        self.visits.removeAll(where: visits.contains)
    }

    public func play(dropID: String, loo: Company, back: String?, returning: Bool, late: Bool) async throws -> any PlayLine {
        try check()
        backs.append(back)
        returns.append(returning)
        guard let item = items.first(where: { $0.id == dropID }) else { throw PoopalzServiceError.api(status: 404, code: "drop_not_found", message: "No such drop.") }
        if item.mine ? returning : late && flushed.contains(dropID) && !live.contains(dropID) {
            let line = FakeLine()
            lines.append(line)
            line.hear(.hi(you: 0, loo: "loo-\(dropID)", f: 0, people: [PlayPerson(seat: 0, name: account?.name)], late: item.mine ? nil : item.from.name))
            return line
        }
        guard item.mine || live.contains(dropID) else { throw PoopalzServiceError.api(status: 409, code: "not_there", message: "They've finished.") }
        let line = FakeLine()
        lines.append(line)
        let pooping = PlayPerson(seat: 0, poo: true, name: item.from.name, kind: item.type)
        let people = item.mine ? [pooping] : [pooping, PlayPerson(seat: 1, hue: 1, name: account?.name)]
        line.hear(.hi(you: people.count - 1, loo: "loo-\(dropID)", f: 0, people: people))
        if item.mine, crowd > 1 { Task { await fill(line, beside: pooping) } }
        if item.mine, item.type == .warning, let elsewhere {
            Task {
                try? await Task.sleep(for: .seconds(6))
                if elsewhere == .lands, let index = items.firstIndex(where: { $0.id == dropID }) { items[index].type = .pizza }
                line.hear(elsewhere == .lands ? .who([PlayPerson(seat: 0, poo: true, name: item.from.name, kind: .pizza)]) : .done)
            }
        }
        return line
    }

    /// Pals, a pal's pals and strangers, some only watching and one asleep.
    private func fill(_ line: FakeLine, beside you: PlayPerson) async {
        let names = ["Felix", "Maya", "Theo", "Sam", "Noa", "Lee"]
        let people = [you] + (1..<crowd).map { seat in
            let poo = seat % 3 != 2 && !(looks && seat == 1)
            return PlayPerson(seat: seat, hue: seat % 8, poo: poo, asleep: seat == 4, name: seat <= names.count ? names[seat - 1] : nil,
                              kind: poo && seat <= names.count ? PooType.allCases[(seat * 4) % PooType.allCases.count] : nil, pal: seat > names.count && seat % 2 == 1 ? "Felix" : nil)
        }
        try? await Task.sleep(for: .seconds(1.5))
        line.hear(.who(people))
        for round in 0..<3 {
            for one in people.dropFirst() where !one.asleep {
                let id = String(format: "%08x", (one.seat * 0x01A7_35F1 + round * 0x0C39_5B2D) & 0x7FFF_FFFF)
                line.hear(.put(PlayThing(id: id, kind: one.kind ?? .goodOl, emoji: pictures.keys.first.map(Chosen.init(picture:)), by: one.seat, x: Double(one.seat * 37 % 90) / 100 + 0.05, y: 1, vx: 0.2, vy: -2)))
                try? await Task.sleep(for: .milliseconds(120))
            }
        }
    }

    public func feed(before: String?, limit: Int) async throws -> FeedPage {
        await read()
        try check()
        // Compare the times as the API writes them (ISO 8601, whole milliseconds, always the same length), so the
        // drop a page ended on is never earlier than its own cursor. Rounding the dates here instead disagreed with
        // the cursor's text about once in a hundred runs, and the next page began with that drop again.
        let cutoff = before.flatMap(ISO8601Format.parse).map(ISO8601Format.string)
        let sorted = items.sorted { $0.at > $1.at }
        let me = account?.id ?? ""
        let mine = (myBowlKeys[me] ?? []).compactMap { Data(base64URL: $0) }.compactMap { try? BowlSeal.Public(rawRepresentation: $0) }
        let page = sorted.filter { cutoff == nil || ISO8601Format.string($0.at) < cutoff! }.prefix(limit).map { item in
            var item = item
            item.here = live.contains(item.id)
            for key in mine {
                guard let details = showing[item.id], let blob = try? BowlSeal.lock(details, for: key, from: item.from.id, to: me, drop: item.id) else { continue }
                item.details = (item.details ?? [:]).merging([BowlSeal.keyID(key): blob]) { $1 }
            }
            return item
        }
        return FeedPage(items: page, nextBefore: page.count == limit ? page.last.map { ISO8601Format.string($0.at) } : nil)
    }

    private var pictures: [String: Data] = [:]
    public func sendPicture(_ png: Data, about dropID: String, drawn: Bool) async throws -> String {
        try check()
        let id = UUID().uuidString.lowercased()
        pictures[id] = png
        if drawn, let index = items.firstIndex(where: { $0.id == dropID && $0.mine }) { items[index].picture = id }
        return id
    }

    /// Puts a picture there, as if a pal had sent it. The crowd throws it about.
    public func keep(_ png: Data, as id: String) { pictures[id] = png }

    public func picture(id: String) async throws -> Data {
        try check()
        guard let png = pictures[id] else { throw PoopalzServiceError.api(status: 404, code: "picture_not_found", message: "That picture is gone.") }
        return png
    }

    public func react(dropID: String, emoji: Chosen, thrown: Bool) async throws {
        try check()
        guard let index = items.firstIndex(where: { $0.id == dropID }) else {
            throw PoopalzServiceError.api(status: 404, code: "not_found", message: "That drop is gone.")
        }
        if items[index].mine { return }
        let me = account!
        items[index].reactions.removeAll { $0.from.id == me.id }
        items[index].reactions.append(Reaction(from: PersonRef(id: me.id, name: me.name), emoji: emoji, at: Date()))
        answer(items[index])
    }

    private var answered: Set<String> = []
    /// Your streak with whoever dropped it goes up. The API does that once a date; here it's once a drop.
    private func answer(_ item: FeedItem) {
        guard let index = palList.firstIndex(where: { $0.id == item.from.id }), answered.insert(item.id).inserted else { return }
        let streak = (palList[index].streak ?? 0) + 1
        (palList[index].streak, palList[index].best) = (streak, max(streak, palList[index].best ?? 0))
    }

    /// A pal's, as if from their phone.
    public func add(_ reaction: Reaction, to dropID: String) {
        if let index = items.firstIndex(where: { $0.id == dropID }) { items[index].reactions.append(reaction) }
    }

    public func unreact(dropID: String) async throws {
        try check()
        let me = account!
        if let index = items.firstIndex(where: { $0.id == dropID }) { items[index].reactions.removeAll { $0.from.id == me.id } }
    }

    /// The keys of those sent as ones from earlier.
    public private(set) var sentEarlier: [String] = []
    public func sendEarlier(type: PooType, to audience: Audience, clientID: String, at: Date, says: Says) async throws -> Drop {
        try check()
        if deletedKeys.contains(clientID) { throw PoopalzServiceError.api(status: 410, code: "drop_deleted", message: "You deleted that one.") }
        if let existing = byClientID[clientID] { return existing }
        let count = if case .pals(let ids) = audience { ids.filter { id in palList.contains { $0.id == id } }.count } else { palList.count }
        let line = says.words == nil ? says.line.map { Says.line($0, for: type, name: account!.name) } : nil
        let drop = Drop(id: makeID("drop"), type: type, at: min(at, Date()), recipientCount: count, words: says.words, ourLine: line)
        (byClientID[clientID], sentEarlier) = (drop, sentEarlier + [clientID])
        items.append(FeedItem(id: drop.id, from: PersonRef(id: account!.id, name: account!.name, handle: account!.handle), type: type, at: drop.at, mine: true, words: drop.words, ourLine: drop.ourLine))
        items.sort { $0.at > $1.at }
        return drop
    }

    /// The last time each drop was asked to move to, even one it doesn't have.
    public private(set) var moves: [String: Date] = [:]
    public func moveDrop(id: String, to at: Date) async throws {
        try check()
        moves[id] = at
        guard let index = items.firstIndex(where: { $0.id == id && $0.mine }) else { throw PoopalzServiceError.api(status: 404, code: "drop_not_found", message: "No such drop.") }
        items[index].at = min(at, Date())
        items.sort { $0.at > $1.at }
    }

    public private(set) var deletedKeys: Set<String> = []
    public func deleteDrop(key: String) async throws {
        try check()
        let id = byClientID[key]?.id ?? key
        deletedKeys.formUnion([key] + byClientID.filter { $0.value.id == id }.keys)
        items.removeAll { $0.id == id && $0.mine }
    }
}
