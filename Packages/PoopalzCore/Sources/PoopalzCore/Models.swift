import CryptoKit
import Foundation

/// You, as the API knows you.
public struct Account: Codable, Sendable, Equatable {
    public var id: String
    public var token: String?
    public var name: String
    public var handle: String
    public var inviteCode: String
    /// How you can sign in: `apple`, `email` or both. Nil or empty for an account from before sign-in.
    public var signIns: [String]?
    /// "Let pals find me" is on.
    public var findable: Bool?

    public init(id: String, token: String? = nil, name: String, handle: String, inviteCode: String, signIns: [String]? = nil) {
        self.id = id
        self.token = token
        self.name = name
        self.handle = handle
        self.inviteCode = inviteCode
        self.signIns = signIns
    }
}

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

/// Someone you picked from your contacts who is already here.
public struct FoundPal: Codable, Sendable, Equatable {
    /// Which of the hashes you sent is theirs.
    public var hash: String
    public var id: String
    public var name: String
    public var handle: String

    public init(hash: String, id: String, name: String, handle: String) {
        self.hash = hash
        self.id = id
        self.name = name
        self.handle = handle
    }
}

/// Emails go to the API as hashes only.
public enum EmailHash {
    public static func of(_ email: String) -> String {
        SHA256.hash(data: Data(email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// The number an invite is texted to goes to the API as a hash only, of the one spelling accounts are matched by, such as
/// +15550100123 (`normalizePhone` in api/src/contact.ts).
public enum PhoneHash {
    /// Where a number saved without its country code is a +1 number. Anywhere else ten digits can look just like one, and
    /// the invite would find a stranger.
    private static let plusOne: Set<String> = ["US", "CA", "PR", "GU", "VI", "AS", "MP"]

    /// Nil when it isn't a number, or we can't tell which country it's in. Then the invite's link still works.
    public static func of(_ typed: String, region: String? = Locale.current.region?.identifier) -> String? {
        number(typed, region: region).map(EmailHash.of)
    }

    static func number(_ typed: String, region: String?) -> String? {
        // Contacts apps can wrap a number in invisible direction marks, and write "+44 (0)20" for +44 20.
        let text = typed.replacing(/\p{Cf}/, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.wholeMatch(of: /\+?[0-9\s().\-\u{2010}-\u{2015}]+/) != nil else { return nil }
        let abroad = text.hasPrefix("+") || text.hasPrefix("00")
        var digits = (abroad ? text.replacing("(0)", with: "", maxReplacements: 1) : text).filter { ("0"..."9").contains($0) }
        if abroad, digits.hasPrefix("00") { digits.removeFirst(2) }
        if abroad, !digits.hasPrefix("1") { return digits.wholeMatch(of: /[2-9][0-9]{7,14}/) == nil ? nil : "+" + digits }
        guard abroad || region.map(plusOne.contains) == true, let match = digits.wholeMatch(of: /1?([2-9][0-9]{2}[2-9][0-9]{6})/) else { return nil }
        return "+1" + match.1
    }
}

/// Everything My Pals shows.
public struct PalList: Codable, Sendable, Equatable {
    public var pals: [Pal]
    /// People who asked to be your pal.
    public var requests: [Pal]
    public var invites: [Invite]
    /// People you asked who haven't said yes yet. `since` is when you asked.
    public var asked: [Pal]?
    public var suggestions: [Suggestion]

    public init(pals: [Pal] = [], requests: [Pal] = [], invites: [Invite] = [], asked: [Pal]? = nil, suggestions: [Suggestion] = []) {
        self.asked = asked
        self.pals = pals
        self.requests = requests
        self.invites = invites
        self.suggestions = suggestions
    }
}

/// Who a drop goes to.
public enum Audience: Sendable, Equatable, Hashable {
    case all
    case pals([String])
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

    public init(id: String, type: PooType, at: Date, recipientCount: Int? = nil, words: String? = nil) {
        self.words = words
        self.id = id
        self.type = type
        self.at = at
        self.recipientCount = recipientCount
    }
}

/// One page of the feed.
public struct FeedPage: Codable, Sendable, Equatable {
    public var items: [FeedItem]
    /// Pass back as `before` for the next page; nil at the end.
    public var nextBefore: String?

    public init(items: [FeedItem], nextBefore: String? = nil) {
        self.items = items
        self.nextBefore = nextBefore
    }
}

/// What a push notification is about, from its payload's `kind`, `dropId`, and `type` or `emoji`.
public struct PushRoute: Equatable, Sendable {
    public enum Kind: String, Sendable { case drop, reaction, pal }
    public var kind: Kind
    /// The drop it's about; nil for a new pal.
    public var dropID: String?
    /// The drop that opened the loo the pal is in, when it isn't their own.
    public var liveDropID: String?

    public init(kind: Kind, dropID: String?) { (self.kind, self.dropID) = (kind, dropID) }

    public init?(userInfo: [AnyHashable: Any]) {
        guard let kind = (userInfo["kind"] as? String).flatMap(Kind.init(rawValue:)) else { return nil }
        let dropID = (userInfo["dropId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        guard kind == .pal || dropID != nil else { return nil }
        self.kind = kind
        self.dropID = dropID
        liveDropID = (userInfo["liveDropId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// The eight reactions on the reaction wheel.
public enum ReactionEmoji: String, CaseIterable, Sendable, Codable, Identifiable {
    case raisedHands = "🙌"
    case clap = "👏"
    case joy = "😂"
    case nauseated = "🤢"
    case salute = "🫡"
    case fire = "🔥"
    case muscle = "💪"
    case roll = "🧻"

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .raisedHands: "Raised hands"
        case .clap: "Clap"
        case .joy: "Tears of joy"
        case .nauseated: "Gross"
        case .salute: "Salute"
        case .fire: "Fire"
        case .muscle: "Strong"
        case .roll: "Toilet roll"
        }
    }
}

extension String {
    /// Whether it's one emoji and nothing else. The API has the last word.
    public var isOneEmoji: Bool {
        guard count == 1, let first = unicodeScalars.first?.properties else { return false }
        return first.isEmojiPresentation || (first.isEmoji && unicodeScalars.contains { $0.value == 0xFE0F })
    }
}

public struct PersonRef: Codable, Sendable, Equatable, Hashable {
    public var id: String
    public var name: String
    public var handle: String?

    public init(id: String, name: String, handle: String? = nil) {
        self.id = id
        self.name = name
        self.handle = handle
    }
}

public struct Reaction: Codable, Sendable, Equatable {
    public var from: PersonRef
    public var emoji: String
    public var picture: String?
    public var at: Date

    public init(from: PersonRef, emoji: Chosen, at: Date) {
        (self.from, self.emoji, picture, self.at) = (from, emoji.emoji, emoji.picture, at)
    }

    public var chosen: Chosen { picture.map(Chosen.init(picture:)) ?? Chosen(emoji) }
}

/// One drop in the feed, yours or a pal's.
public struct FeedItem: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var from: PersonRef
    public var type: PooType
    public var at: Date
    public var mine: Bool
    public var reactions: [Reaction]
    /// What they wrote about it.
    public var words: String?
    /// The picture they drew of it.
    public var picture: String?
    /// What to show it as.
    public var chosen: Chosen { Chosen(type.emoji, picture: picture) }
    /// Whoever dropped it is still in their loo, so you can go in. Nil from an API that doesn't say.
    public var here: Bool?

    public init(id: String, from: PersonRef, type: PooType, at: Date, mine: Bool, reactions: [Reaction] = [], words: String? = nil, picture: String? = nil, here: Bool? = nil) {
        (self.words, self.picture) = (words, picture)
        self.id = id
        self.from = from
        self.type = type
        self.at = at
        self.mine = mine
        self.reactions = reactions
        self.here = here
    }

    /// Each emoji or picture with its count and whether you sent one, in reaction-wheel order, then any others.
    public func tally(me: String?) -> [(emoji: Chosen, count: Int, mine: Bool)] {
        var order = ReactionEmoji.allCases.map { Chosen($0.rawValue) }
        for reaction in reactions where !order.contains(reaction.chosen) { order.append(reaction.chosen) }
        return order.compactMap { emoji in
            let matching = reactions.filter { $0.chosen == emoji }
            guard !matching.isEmpty else { return nil }
            return (emoji, matching.count, matching.contains { $0.from.id == me })
        }
    }
}

/// The API's error body: `{error: {code, message}}`.
public struct APIErrorBody: Codable, Sendable, Equatable {
    public struct Inner: Codable, Sendable, Equatable {
        public var code: String
        public var message: String
    }
    public var error: Inner
}

extension JSONDecoder {
    /// Dates as ISO 8601, with or without fractional seconds, or as Unix seconds or milliseconds.
    public static var poopalz: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let number = try? container.decode(Double.self) {
                return Date(timeIntervalSince1970: number > 10_000_000_000 ? number / 1000 : number)
            }
            let string = try container.decode(String.self)
            if let date = ISO8601Format.parse(string) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO 8601 date: \(string)")
        }
        return decoder
    }
}

extension JSONEncoder {
    public static var poopalz: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(ISO8601Format.string(date))
        }
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}

extension Date {
    /// The same moment as it's written down, so a saved time and one in memory compare equal.
    var toTheMillisecond: Date { asWritten(self) }
}

private func asWritten(_ date: Date) -> Date { ISO8601Format.parse(ISO8601Format.string(date)) ?? date }

enum ISO8601Format {
    static func parse(_ string: String) -> Date? {
        if let date = try? Date(string, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true).timeZone(separator: .omitted)) { return date }
        if let date = try? Date(string, strategy: .iso8601) { return date }
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFraction.date(from: string)
    }

    static func string(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        // The formatter cuts rather than rounds, and a time read from "…120Z" can sit a hair under it.
        return formatter.string(from: date.addingTimeInterval(0.000_01))
    }
}
