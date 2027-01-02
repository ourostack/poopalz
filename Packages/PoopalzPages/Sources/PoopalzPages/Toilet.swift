#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// The Toilet: what your pals have dropped, and what everybody made of it.
struct Toilet: Page {
    struct Duo: Equatable { var pal: PersonRef, since: Date }

    var items: [FeedItem]
    var me: PersonRef
    /// Days, weeks and months turn over by this one.
    var calendar: Calendar
    /// Your pals, each with the day you became a duo.
    var duos: [Duo] = []
    /// What pals showed you of how it went, by drop.
    var innerBowls: [String: String] = [:]
    /// The drop you're saying "me too" to, and those you have.
    private var joining: String?
    private var joined: Set<String> = []
    /// Which pal's drop each visit was to.
    private var joins: [String: String] = [:]
    private var visits = 0
    private var go: Go?

    init(items: [FeedItem], me: PersonRef, calendar: Calendar, duos: [Duo] = [], innerBowls: [String: String] = [:]) {
        (self.items, self.me, self.calendar, self.duos, self.innerBowls) = (items, me, calendar, duos, innerBowls)
    }

    func page(now: Date) -> Node {
        let rows = items.map { (at: $0.at, node: row($0, now: now)) } + duos.map { (at: $0.since, node: row($0, now: now)) }
        return Node("Stack", "toilet", ["gap": "medium"], rows.sorted { $0.at > $1.at }.map(\.node) + (items.isEmpty ? nobodyYet : []))
    }

    private var nobodyYet: [Node] {
        let (title, words) = duos.isEmpty
            ? ("All quiet in here", "When you or your pals drop one, it lands here. Go pick your poo!")
            : ("Who's going first?", "Drop one and they'll know. No pressure. Well, a little pressure.")
        return [
            Node("Heading", "toilet-empty", ["text": .text(title), "level": 2]),
            Node("Text", "toilet-empty-words", ["text": .text(words)]),
            Node("Screen.Button", Self.pickID, ["label": "Pick your poo"]),
        ]
    }

    private func row(_ duo: Duo, now: Date) -> Node {
        let id = "duo-\(duo.pal.id)"
        return Node("Screen.Item", id, [
            "title": "You and \(duo.pal.name)", "description": "A duo since \(timeAgo(duo.since, now: now, calendar: calendar))",
            "variant": "outline", "mediaSize": "icon", "media": "\(id)-hands",
        ], [Node("Text", "\(id)-hands", ["text": "🙌"])])
    }

    private func row(_ item: FeedItem, now: Date) -> Node {
        let tally = item.tally(me: me.id)
        let mine = tally.contains { $0.emoji == Self.cheer && $0.mine }
        let badges = tally.map { entry in
            Node("Badge", "\(item.id)-from-\(entry.emoji.picture ?? entry.emoji.emoji)",
                 ["text": "\(entry.emoji.emoji) \(entry.names.joined(separator: ", "))", "tone": entry.mine ? "info" : "neutral"])
        }
        let said = (item.words.map { "“\($0)”" } ?? item.ourLine).map { [Node("Text", "\(item.id)-said", ["text": .text($0)])] } ?? []
        let shown = innerBowls[item.id].map { [
            Node("Text", "\(item.id)-bowl", ["text": "🥣 \(item.from.name)'s inner bowl: only pals they picked", "tone": "muted"]),
            Node("Text", "\(item.id)-bowl-words", ["text": .text($0)]),
        ] } ?? []
        let joins = [
            canJoin(item, now: now) ? Node("Screen.Button", Self.meTooID(item), ["label": "Me too!", "variant": "soft"]) : nil,
            canBarge(item) ? Node("Screen.Button", Self.bargeID(item), ["label": "Barge in", "@label": "Barge in on \(item.from.name)", "variant": "soft"]) : nil,
        ].compactMap(\.self)
        let poo = Node("Text", "\(item.id)-poo", ["text": .text(item.chosen.emoji)])
        let react = Node("Screen.Button", Self.reactID(item), ["label": .text((mine ? "Take back " : "React ") + Self.cheer.emoji)])
        // The button goes under the words, because after them it squeezes them on a phone.
        return Node("Screen.Item", item.id, [
            "title": .text(item.mine ? "You" : item.from.name),
            "description": "dropped \(item.type.one) · \(timeAgo(item.at, now: now, calendar: calendar))",
            "variant": "outline", "mediaSize": "icon", "media": .text(poo.id),
        ], [poo] + said + shown
            + (joins.isEmpty ? [] : [Node("Stack", "\(item.id)-joins", ["direction": "horizontal", "gap": "small"], joins)]) + badges + (item.mine ? [] : [react]))
    }

    mutating func hear(_ event: Event, now: Date) -> Job? {
        if event.name == "press" { press(event.id, now: now) }
        if event.name == "returned", event.id == "metoo" { sendToo(event.value["kind"]?.text.flatMap(PooType.init(rawValue:)), now: now) }
        if event.name == "news", event.id == "loo", let drop = event.value["drop"]?.text {
            put(event.value["kind"]?.text.flatMap(PooType.init(rawValue:)), as: drop, now: now)
        }
        return nil
    }

    mutating func takeGo() -> Go? {
        defer { go = nil }
        return go
    }

    /// "Me too!" sits on a pal's drop while it's news.
    private func canJoin(_ item: FeedItem, now: Date) -> Bool { !item.mine && !joined.contains(item.id) && now.timeIntervalSince(item.at) < 3600 }
    private func canBarge(_ item: FeedItem) -> Bool { item.here == true && !item.mine }

    /// It's a drop of your own, with a loo of its own. With no `kind` you changed your mind.
    private mutating func sendToo(_ kind: PooType?, now: Date) {
        defer { joining = nil }
        guard let kind, let joining else { return }
        let drop = visit(joining)
        put(kind, as: drop, now: now)
        go = .open("loo", given: .fields(["drop": .text(drop), "kind": .text(kind.rawValue), "pals": pals, "name": .text(me.name)]))
    }

    /// Each time in a loo can bring a drop of yours, so each has an id of its own.
    private mutating func visit(_ item: String) -> String {
        visits += 1
        let drop = "\(item)-too-\(visits)"
        joins[drop] = item
        return drop
    }

    /// What you dropped on a visit. A 🚨 that lands becomes what it was, and a false alarm goes.
    private mutating func put(_ kind: PooType?, as drop: String, now: Date) {
        guard let item = joins[drop] else { return }
        joined.insert(item)
        let old = items.firstIndex { $0.id == drop }
        switch (kind, old) {
        case (let kind?, let old?): items[old].type = kind
        case (let kind?, nil): items.insert(FeedItem(id: drop, from: me, type: kind, at: now, mine: true), at: 0)
        case (nil, let old?): items.remove(at: old)
        case (nil, nil): break
        }
    }

    private var pals: Value { .number(Double(duos.count)) }

    private mutating func bargeIn(on item: FeedItem) -> Go {
        let host = PlayPerson(seat: 0, poo: item.type != .warning, name: item.from.name, kind: item.type)
        let people = (try? JSONDecoder().decode(Value.self, from: JSONEncoder().encode([host]))) ?? .list([])
        return .open("loo", given: .fields(["drop": .text(visit(item.id)), "pal": .text(item.from.name), "people": people, "pals": pals, "name": .text(me.name)]))
    }

    mutating func press(_ id: String, now: Date) {
        if id == Self.pickID {
            go = .to("drop")
        } else if let item = items.first(where: { Self.meTooID($0) == id }) {
            guard canJoin(item, now: now) else { return }
            (joining, go) = (item.id, .open("metoo", given: .fields(["pals": pals])))
        } else if let item = items.first(where: { Self.bargeID($0) == id }) {
            if canBarge(item) { go = bargeIn(on: item) }
        } else {
            react(id, now: now)
        }
    }

    /// Sends the reaction the pressed button is for in place of any other you sent, or takes it back.
    private mutating func react(_ id: String, now: Date) {
        guard let index = items.firstIndex(where: { Self.reactID($0) == id && !$0.mine }) else { return }
        let sent = items[index].reactions.contains { $0.from.id == me.id && $0.chosen == Self.cheer }
        items[index].reactions.removeAll { $0.from.id == me.id }
        if !sent {
            items[index].reactions.append(Reaction(from: me, emoji: Self.cheer, at: now))
        }
    }

    /// When a time on the page next reads differently.
    func nextChange(after now: Date) -> Date? {
        (items.map(\.at) + duos.map(\.since)).map { $0.addingTimeInterval((minutesGone(since: $0, now: now) + 1) * 60) }.min()
    }

    private static let cheer = Chosen(ReactionEmoji.raisedHands.rawValue)
    private static func reactID(_ item: FeedItem) -> String { "\(item.id)-react" }
    private static func meTooID(_ item: FeedItem) -> String { "\(item.id)-metoo" }
    private static func bargeID(_ item: FeedItem) -> String { "\(item.id)-barge" }
    private static let pickID = "toilet-pick"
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
                     words: "Open a window. Open them all.", here: true),
            FeedItem(id: "d2", from: me, type: .baby, at: now.addingTimeInterval(-3 * 3600), mine: true,
                     reactions: [Reaction(from: felix, emoji: "🔥", at: now.addingTimeInterval(-2 * 3600))],
                     ourLine: "🤏 Sam did a small one. It counts! 💩"),
        ], me: me, calendar: calendar, duos: [Duo(pal: maya, since: now.addingTimeInterval(-3 * 86400)), Duo(pal: felix, since: now.addingTimeInterval(-40 * 86400))],
            innerBowls: ["d1": "Type 6, in a hurry"])
    }
}
