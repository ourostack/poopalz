#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// The Toilet: what your pals have dropped, and what everybody made of it.
struct Toilet: Page {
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
        let said = (item.words.map { "“\($0)”" } ?? item.ourLine).map { [Node("Text", "\(item.id)-said", ["text": .text($0)])] } ?? []
        let poo = Node("Text", "\(item.id)-poo", ["text": .text(item.chosen.emoji)])
        let react = Node("Screen.Button", Self.reactID(item), ["label": .text((mine ? "Take back " : "React ") + Self.cheer.emoji)])
        var props: [String: Prop] = [
            "title": .text(item.mine ? "You" : item.from.name),
            "description": "dropped \(item.type.one) · \(timeAgo(item.at, now: now, calendar: calendar))",
            "variant": "outline", "mediaSize": "icon", "media": .text(poo.id),
        ]
        // Reactions are for pals' poos.
        if !item.mine { props["actions"] = .list([react.id]) }
        return Node("Screen.Item", item.id, props, [poo] + said + badges + (item.mine ? [] : [react]))
    }

    mutating func hear(_ event: Event, now: Date) -> Job? {
        if event.name == "press" { press(event.id, now: now) }
        return nil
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

extension Toilet {
    /// Made-up pals, until pages read the real feed.
    static func madeUp(now: Date) -> Toilet {
        // The host sends the time zone's name, and Swift has no zone tables here, so days turn over in UTC for now.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let felix = PersonRef(id: "felix", name: "Felix"), maya = PersonRef(id: "maya", name: "Maya"), me = PersonRef(id: "me", name: "Sam")
        return Toilet(items: [
            FeedItem(id: "d1", from: felix, type: .stanky, at: now.addingTimeInterval(-6 * 60), mine: false,
                     reactions: [Reaction(from: maya, emoji: "🙌", at: now.addingTimeInterval(-5 * 60))],
                     words: "Open a window. Open them all."),
            FeedItem(id: "d2", from: me, type: .baby, at: now.addingTimeInterval(-3 * 3600), mine: true,
                     reactions: [Reaction(from: felix, emoji: "🔥", at: now.addingTimeInterval(-2 * 3600))],
                     ourLine: "🤏 Sam did a small one. It counts! 💩"),
        ], me: me, calendar: calendar)
    }
}
