#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// A friend you share drops with.
public struct Pal: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var handle: String?
    /// When you became pals.
    public var since: Date?
    /// You don't get pings about them. Nobody else sees that.
    public var muted: Bool?
    /// On how many dates one of you went and the other answered, since you last lost it, and the most it has been.
    public var streak: Int?
    public var best: Int?

    public init(id: String, name: String, handle: String? = nil, since: Date? = nil, streak: Int? = nil, best: Int? = nil) {
        (self.streak, self.best) = (streak, best)
        self.id = id
        self.name = name
        self.handle = handle
        self.since = since
    }
}

/// An invite made for one person. The API doesn't know who that is; this phone does.
public struct Invite: Codable, Sendable, Equatable, Identifiable {
    public var code: String
    public var at: Date
    /// When they tapped Get Poopalz on the invite's page.
    public var openedAt: Date?
    /// The pal who joined with it.
    public var joinedId: String?
    /// They've signed up, and haven't said yes yet.
    public var here: Bool?

    public var id: String { code }

    public init(code: String, at: Date, openedAt: Date? = nil, joinedId: String? = nil, here: Bool? = nil) {
        self.here = here
        self.code = code
        self.at = at
        self.openedAt = openedAt
        self.joinedId = joinedId
    }
}

/// Someone you might know: a pal of a pal.
public struct Suggestion: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var handle: String
    /// A pal you both have.
    public var via: String

    public init(id: String, name: String, handle: String, via: String) {
        self.id = id
        self.name = name
        self.handle = handle
        self.via = via
    }
}

/// Someone you invited, and how far they've got.
public struct InvitedPerson: Sendable, Identifiable, Equatable {
    public enum Status: Sendable, Equatable { case sent(Date), opened, here, pals }
    /// The invite's code, or "@handle" for someone you asked by handle.
    public var id: String
    public var name: String
    public var status: Status
    /// The invite, when there's one to take back.
    public var invite: Invite?
    public var nudgedAt: Date?

    public init(id: String, name: String, status: Status, invite: Invite? = nil, nudgedAt: Date? = nil) {
        (self.id, self.name, self.status, self.invite, self.nudgedAt) = (id, name, status, invite, nudgedAt)
    }
}

extension InvitedPerson {
    /// Everyone you've invited or asked, and where they're at. Someone who said yes stays for a week.
    /// - `waiting`: the invites nobody has joined with. `joined` is who did with the others.
    /// - `known`: who this phone sent something to, by the invite's code or "@handle", and when it last nudged them.
    public static func list(waiting: [Invite], joined: Set<String>, asked: [Pal], pals: [Pal], now: Date, known: (String) -> (name: String, nudgedAt: Date?)?) -> [InvitedPerson] {
        let fresh = pals.filter { ($0.since ?? .distantPast) > now.addingTimeInterval(-7 * 86_400) }
        var said = fresh.filter { joined.contains($0.id) }
        var open: [InvitedPerson] = []
        for invite in waiting {
            let person = known(invite.code)
            // They joined some other way, such as your handle, so the invite never heard. Their name is all there is to go on.
            if let person, let pal = pals.first(where: { !joined.contains($0.id) && $0.name.lowercased() == person.name.lowercased() && ($0.since ?? .distantPast) > invite.at }) {
                if fresh.contains(pal), !said.contains(pal) { said.append(pal) }
                continue
            }
            open.append(InvitedPerson(id: invite.code, name: person?.name ?? "Someone you invited", status: invite.here == true ? .here : invite.openedAt == nil ? .sent(invite.at) : .opened,
                                      invite: invite, nudgedAt: person?.nudgedAt))
        }
        return open + asked.map { pal in
            let id = "@\(pal.handle ?? pal.id)"
            return InvitedPerson(id: id, name: pal.name, status: .here, nudgedAt: known(id)?.nudgedAt)
        } + said.map { InvitedPerson(id: $0.id, name: $0.name, status: .pals) }
    }
}
