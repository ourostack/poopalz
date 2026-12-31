#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// What outlives the app, whichever page is open: who is signed in, and the invite that still wants an answer.
struct Kept {
    enum Name: String, CaseIterable {
        case token = "api-token"
        case account = "account-id"
        case own = "invite-code"
        case invite = "pending-invite"
    }

    private(set) var session = Session()
    /// `code` for one to answer, `dead` for one they haven't closed yet, or nothing.
    private(set) var invite = Value.nothing
    /// Whether the device has said what it has, even if that was that it couldn't look.
    private(set) var isKnown = false

    /// What we'd still take the device's word for.
    private var unread = Set(Name.allCases)
    private var asked: [String: (name: Name, reads: Bool)] = [:]
    /// What the device couldn't open or save just then, such as while the phone is locked.
    private var again: [Name] = []

    mutating func signIn(_ session: Session) {
        self.session = session
        unread.subtract([.token, .account, .own])
    }

    /// Says whether that's news.
    mutating func hold(_ invite: Value) -> Bool {
        guard invite != self.invite || unread.contains(.invite) else { return false }
        self.invite = invite
        unread.remove(.invite)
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
        case .token: return .ask(kind: "key-write", input: .fields(["key": key, "bytes": .number(0)]), bytes: [Data((session.token ?? "").utf8)])
        case .account: value = session.account.map(Value.text) ?? .nothing
        case .own: value = session.own.map(Value.text) ?? .nothing
        case .invite: value = invite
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
        if error == "locked" {
            if !again.contains(name) { again.append(name) }
        } else if reads, unread.remove(name) != nil {
            switch name {
            case .token: session.token = value?.number.flatMap { Int(exactly: $0) }.flatMap { bytes.indices.contains($0) ? String(decoding: bytes[$0], as: UTF8.self) : nil }
            case .account: session.account = value?.text
            case .own: session.own = value?.text
            case .invite: invite = value ?? .nothing
            }
        }
        if !isKnown { isKnown = !asked.values.contains { $0.reads } }
        return true
    }
}
