#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Who a drop goes to.
public enum Audience: Sendable, Equatable, Hashable {
    case all
    case pals([String])
}

extension Audience: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let all = try? container.decode(String.self), all == "all" {
            self = .all
        } else {
            self = .pals(try container.decode([String].self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .all: try container.encode("all")
        case .pals(let ids): try container.encode(ids)
        }
    }
}

/// A drop as the API returns it after sending.
public struct Drop: Codable, Sendable, Equatable {
    public var id: String
    public var type: PooType
    public var at: Date
    /// How many pals it went to.
    public var recipientCount: Int?
    /// Your own words, if they went with it.
    public var words: String?
    /// The line of ours your pals were sent, when they weren't your own words.
    public var ourLine: String?

    public init(id: String, type: PooType, at: Date, recipientCount: Int? = nil, words: String? = nil, ourLine: String? = nil) {
        (self.words, self.ourLine) = (words, ourLine)
        self.id = id
        self.type = type
        self.at = at
        self.recipientCount = recipientCount
    }
}

/// Who you can share a loo with. Older versions of the app ask for only pals.
public enum Company: String, Codable, Sendable { case pals, anyone }

/// What the API is asked when a drop is sent.
public struct DropBody: Encodable, Sendable {
    var type: PooType
    var to: Audience
    /// The outbox's key. The API answers a second one with the same key with the first.
    var clientId: String?
    var at: Date?
    var with: String?
    var too: String?
    /// The calendar day it was where you are. Without one the API takes the day it was at Greenwich.
    var day: String?
    var loo: Company?
    var line: Int?
    var words: String?
    var brewed: String?
    var earlier: Bool?

    public init(type: PooType, to: Audience, clientID: String? = nil, at: Date? = nil, with: String? = nil, too: String? = nil, day: String?, loo: Company? = nil, says: Says, brewed: String? = nil, earlier: Bool? = nil) {
        (self.type, self.to, clientId, self.at, self.with, self.too) = (type, to, clientID, at, with, too)
        (self.day, self.loo, line, words, self.brewed, self.earlier) = (day, loo, says.line, says.words, brewed, earlier)
    }

    /// One that waits, as it's sent again.
    public init(_ drop: OutboxDrop, day: String?) {
        self.init(type: drop.type, to: drop.audience, clientID: drop.id, at: drop.at, too: drop.too, day: day, says: drop.says ?? Says(), brewed: drop.brewed, earlier: drop.earlier)
    }
}

/// What it answers with.
public struct DropResponse: Decodable, Sendable { public var drop: Drop }
