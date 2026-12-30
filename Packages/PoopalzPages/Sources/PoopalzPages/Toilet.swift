#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// The Toilet: what your pals have dropped, and what everybody made of it.
struct Toilet {
    var items: [FeedItem]
    var me: PersonRef
    /// Days, weeks and months turn over by this one.
    var calendar: Calendar

    func page(now: Date) -> Node {
        Node("Stack", "toilet", ["gap": "medium"], items.map { row($0, now: now) })
    }

    private func row(_ item: FeedItem, now: Date) -> Node {
        let tally = item.tally(me: me.id)
        let mine = tally.contains { $0.emoji == Self.cheer && $0.mine }
        let badges = tally.map { entry in
            Node("Badge", "\(item.id)-from-\(entry.emoji.picture ?? entry.emoji.emoji)",
                 ["text": "\(entry.emoji.emoji) \(entry.names.joined(separator: ", "))"])
        }
        let words = [
            Node("Heading", "\(item.id)-name", ["text": .text(item.mine ? "You" : item.from.name), "level": 2]),
            Node("Text", "\(item.id)-what", ["text": "dropped \(item.type.one) · \(timeAgo(item.at, now: now, calendar: calendar))", "tone": "muted"]),
        ]
        let react = Node("Screen.Button", Self.reactID(item), ["label": .text((mine ? "Take back " : "React ") + Self.cheer.emoji)])
        return Node("Card", item.id, [:], [
            Node("Stack", "\(item.id)-row", ["direction": "horizontal", "gap": "medium"], [
                Node("Text", "\(item.id)-poo", ["text": .text(item.chosen.emoji)]),
                Node("Stack", "\(item.id)-words", ["gap": "small"], words + badges + (item.mine ? [] : [react])),
            ]),
        ])
    }

    /// Sends the reaction the pressed button is for in place of any other you sent, or takes it back.
    mutating func press(_ id: String, now: Date) {
        guard let index = items.firstIndex(where: { Self.reactID($0) == id && !$0.mine }) else { return }
        let sent = items[index].reactions.contains { $0.from.id == me.id && $0.chosen == Self.cheer }
        items[index].reactions.removeAll { $0.from.id == me.id }
        if !sent {
            items[index].reactions.append(Reaction(from: me, emoji: Self.cheer, at: now))
        }
    }

    /// When a time on the page next reads differently.
    func nextChange(after now: Date) -> Date? {
        items.map { $0.at.addingTimeInterval((minutesGone(since: $0.at, now: now) + 1) * 60) }.min()
    }

    private static let cheer = Chosen(ReactionEmoji.raisedHands.rawValue)
    private static func reactID(_ item: FeedItem) -> String { "\(item.id)-react" }
}
