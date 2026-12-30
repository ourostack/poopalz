#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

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
    /// The line of ours their pals were sent, when they wrote nothing. Nil on one from before the API kept it.
    public var ourLine: String?
    /// The picture they drew of it.
    public var picture: String?
    /// How it went, if you're in their inner bowl: locked for each of your phones' keys, by key id.
    public var details: [String: String]?
    /// What to show it as.
    public var chosen: Chosen { Chosen(type.emoji, picture: picture) }
    /// Whoever dropped it is still in their loo, so you can go in. Nil from an API that doesn't say.
    public var here: Bool?

    public init(id: String, from: PersonRef, type: PooType, at: Date, mine: Bool, reactions: [Reaction] = [], words: String? = nil, ourLine: String? = nil, picture: String? = nil, here: Bool? = nil) {
        (self.words, self.ourLine, self.picture) = (words, ourLine, picture)
        self.id = id
        self.from = from
        self.type = type
        self.at = at
        self.mine = mine
        self.reactions = reactions
        self.here = here
    }

    /// Each emoji or picture with whoever sent it, you first, in reaction-wheel order, then any others.
    public func tally(me: String?) -> [(emoji: Chosen, names: [String], mine: Bool)] {
        var order = ReactionEmoji.allCases.map { Chosen($0.rawValue) }
        for reaction in reactions where !order.contains(reaction.chosen) { order.append(reaction.chosen) }
        return order.compactMap { emoji in
            let matching = reactions.filter { $0.chosen == emoji }
            guard !matching.isEmpty else { return nil }
            let others = matching.filter { $0.from.id != me }
            let mine = others.count < matching.count
            return (emoji, (mine ? ["You"] : []) + others.map(\.from.name), mine)
        }
    }
}
