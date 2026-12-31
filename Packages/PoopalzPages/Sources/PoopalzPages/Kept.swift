#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// What outlives the app, whichever page is open: who is signed in, and the invites that still want an answer.
struct Kept {
    enum Name: String, CaseIterable {
        case token = "api-token"
        case account = "account-id"
        case invites = "pending-invite"
    }

    private var signedIn = Session()
    var session: Session {
        var session = signedIn
        session.isUnsure = session.token == nil && unread.contains(.token)
        return session
    }
    /// The oldest first, as `Invite.kept` has each.
    private(set) var invites: [Value] = []
    /// Whether the device has answered at all, even if it couldn't look.
    private(set) var isKnown = false
    var hasInvites: Bool { !unread.contains(.invites) }

    /// What we'd still take the device's word for.
    private var unread = Set(Name.allCases)
    private var asked: [String: (name: Name, reads: Bool)] = [:]
    /// What the device couldn't open or save just then, such as while the phone is locked.
    private var again: [Name] = []

    mutating func signIn(_ session: Session) {
        signedIn = session
        unread.subtract([.token, .account])
    }

    /// Says whether that's news. What's saved has to be read first, so it isn't written over.
    mutating func hold(_ invites: [Value]) -> Bool {
        guard hasInvites, invites != self.invites else { return false }
        self.invites = invites
        return true
    }

    // MARK: Asking the device

    /// Reads what we don't know yet, and saves the rest as it is now.
    mutating func work(for name: Name, id: String) -> Job.Work {
        let reads = unread.contains(name), key = Value.text(name.rawValue), kind = name == .token ? "key" : "setting"
        asked[id] = (name, reads)
        if reads { return .ask(kind: "\(kind)-read", input: .fields(["key": key])) }
        let value: Value
        switch name {
        case .token: return .ask(kind: "key-write", input: .fields(["key": key, "bytes": .number(0)]), bytes: [Data((signedIn.token ?? "").utf8)])
        case .account: value = signedIn.account.map(Value.text) ?? .nothing
        case .invites: value = .list(invites)
        }
        return .ask(kind: "setting-write", input: .fields(["key": key, "value": value]))
    }

    /// What to ask again, now that something has happened that may have unlocked it.
    mutating func takeAgain() -> [Name] {
        defer { again = [] }
        return again
    }

    /// Hears an answer to one of these. False when it's somebody else's.
    mutating func hear(_ id: String, _ value: Value?, error: String?, _ bytes: [Data]) -> Bool {
        guard let (name, reads) = asked.removeValue(forKey: id) else { return false }
        // Only these say there's nothing there, or no way to keep it. Anything else may go better later.
        if let error, !["missing", "damaged", "unsupported"].contains(error) {
            if !again.contains(name) { again.append(name) }
        } else if reads, unread.remove(name) != nil {
            switch name {
            case .token: signedIn.token = value?.number.flatMap { Int(exactly: $0) }.flatMap { bytes.indices.contains($0) ? String(decoding: bytes[$0], as: UTF8.self) : nil }
            case .account: signedIn.account = value?.text
            case .invites: invites = value?.list ?? []
            }
        }
        if !isKnown { isKnown = !asked.values.contains { $0.reads } }
        return true
    }
}
