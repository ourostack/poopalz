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
