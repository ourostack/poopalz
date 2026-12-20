import Foundation

/// An in-memory Poopalz API for tests, previews and UI tests. Behaves like the contract: tokens, pals by invite
/// code, drops into a feed, reactions.
public actor FakePoopalzService: PoopalzService {
    public struct Seed: Sendable {
        public var pals: [Pal]
        public var feed: [FeedItem]
        /// Invite codes that resolve to a pal when added.
        public var invites: [String: Pal]

        public init(pals: [Pal] = [], feed: [FeedItem] = [], invites: [String: Pal] = [:]) {
            self.pals = pals
            self.feed = feed
            self.invites = invites
        }

        /// A friendly crowd for screenshots and previews.
        public static func crowd(now: Date = Date()) -> Seed {
            let ethan = Pal(id: "pal-ethan", name: "Ethan", handle: "ethangoldshitz")
            let maya = Pal(id: "pal-maya", name: "Maya", handle: "mayadays")
            let josh = Pal(id: "pal-josh", name: "Josh", handle: "joshm")
            let feed = [
                FeedItem(id: "d1", from: PersonRef(id: ethan.id, name: ethan.name, handle: ethan.handle), type: .stanky,
                         at: now.addingTimeInterval(-6 * 60), mine: false,
                         reactions: [Reaction(from: PersonRef(id: maya.id, name: maya.name), emoji: "🤢", at: now.addingTimeInterval(-5 * 60)),
                                     Reaction(from: PersonRef(id: josh.id, name: josh.name), emoji: "😂", at: now.addingTimeInterval(-4 * 60))]),
                FeedItem(id: "d2", from: PersonRef(id: maya.id, name: maya.name, handle: maya.handle), type: .perfect,
                         at: now.addingTimeInterval(-52 * 60), mine: false,
                         reactions: [Reaction(from: PersonRef(id: ethan.id, name: ethan.name), emoji: "🙌", at: now.addingTimeInterval(-50 * 60)),
                                     Reaction(from: PersonRef(id: josh.id, name: josh.name), emoji: "🙌", at: now.addingTimeInterval(-49 * 60)),
                                     Reaction(from: PersonRef(id: josh.id, name: josh.name), emoji: "🫡", at: now.addingTimeInterval(-48 * 60))]),
                FeedItem(id: "d3", from: PersonRef(id: josh.id, name: josh.name, handle: josh.handle), type: .coffee,
                         at: now.addingTimeInterval(-3 * 3600), mine: false, reactions: []),
            ]
            return Seed(pals: [ethan, maya, josh], feed: feed,
                        invites: ["OREN42": Pal(id: "pal-oren", name: "Oren", handle: "oren")])
        }
    }

    private var account: Account?
    private var palList: [Pal]
    private var items: [FeedItem]
    private let invites: [String: Pal]
    private var nextID = 100
    public private(set) var devices: [String] = []
    /// When true, every call fails as if offline.
    public var offline = false

    public init(seed: Seed = Seed(), account: Account? = nil) {
        self.palList = seed.pals
        self.items = seed.feed
        self.invites = seed.invites
        self.account = account
    }

    public func setOffline(_ offline: Bool) { self.offline = offline }

    private func check(signedIn: Bool = true) throws {
        if offline { throw PoopalzServiceError.unreachable }
        if signedIn, account == nil { throw PoopalzServiceError.api(status: 401, code: "unauthorized", message: "Sign in first.") }
    }

    private func makeID(_ prefix: String) -> String {
        nextID += 1
        return "\(prefix)-\(nextID)"
    }

    public func createAccount(name: String) async throws -> Account {
        try check(signedIn: false)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw PoopalzServiceError.api(status: 400, code: "invalid_name", message: "Pick a name first.") }
        let handle = trimmed.lowercased().filter { $0.isLetter || $0.isNumber }
        let created = Account(id: makeID("me"), token: "fake-token", name: trimmed, handle: handle.isEmpty ? "pal" : handle, inviteCode: "POO\(nextID)")
        account = created
        return created
    }

    public func me() async throws -> Account {
        try check()
        return account!
    }

    public func updateMe(name: String) async throws -> Account {
        try check()
        account!.name = name
        return account!
    }

    public func deleteMe() async throws {
        try check()
        account = nil
        palList = []
        items = []
    }

    public func registerDevice(apnsToken: String, environment: String) async throws {
        try check()
        devices.append(apnsToken)
    }

    public func addPal(inviteCode: String) async throws -> Pal {
        try check()
        if inviteCode == account?.inviteCode { throw PoopalzServiceError.api(status: 400, code: "self", message: "That's your own code, silly.") }
        guard let pal = invites[inviteCode.uppercased()] ?? invites[inviteCode] else {
            throw PoopalzServiceError.api(status: 404, code: "not_found", message: "No pal has that code.")
        }
        if !palList.contains(pal) { palList.append(pal) }
        return pal
    }

    public func pals() async throws -> [Pal] {
        try check()
        return palList
    }

    public func removePal(id: String) async throws {
        try check()
        palList.removeAll { $0.id == id }
    }

    public func sendDrop(type: PooType, to audience: Audience) async throws -> Drop {
        try check()
        let drop = Drop(id: makeID("drop"), type: type, at: Date())
        let me = account!
        items.insert(FeedItem(id: drop.id, from: PersonRef(id: me.id, name: me.name, handle: me.handle), type: type, at: drop.at, mine: true), at: 0)
        return drop
    }

    public func feed(before: Date?, limit: Int) async throws -> [FeedItem] {
        try check()
        let sorted = items.sorted { $0.at > $1.at }
        return Array(sorted.filter { before == nil || $0.at < before! }.prefix(limit))
    }

    public func react(dropID: String, emoji: String) async throws {
        try check()
        guard let index = items.firstIndex(where: { $0.id == dropID }) else {
            throw PoopalzServiceError.api(status: 404, code: "not_found", message: "That drop is gone.")
        }
        let me = account!
        items[index].reactions.append(Reaction(from: PersonRef(id: me.id, name: me.name), emoji: emoji, at: Date()))
    }
}
