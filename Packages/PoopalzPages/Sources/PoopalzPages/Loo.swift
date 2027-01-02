#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// The loo: you and your pals on the toilet at the same time. Yours after a drop, or a pal's you came in to.
struct Loo: Page {
    private struct Headline { var words: String, under: String, until: Date }
    private enum Ending { case flushed, falseAlarm }

    /// Whose loo it is, when it isn't yours.
    private let host: String?
    private let you: Int
    /// For your initials, if the page that opened this knows it.
    private let name: String?
    /// This time in the loo, so what's been thrown stays for as long as it lasts.
    private let room: String
    private var people: [PlayPerson]
    /// How many pals you tell, or `everyone` while the page doesn't know how many that is.
    private var pals: Int
    /// What the page that sends yours calls it, when it really goes.
    private let drop: String?
    private var news: Value?
    static let everyone = -1
    /// How yours went: what your pals were told.
    private var told: String?
    /// Yours was brewing first.
    private var landed = false
    /// The big line says this first, for a moment.
    private var headline: Headline?
    private var ending: Ending?
    /// Once it's over it closes by itself, when everything has gone down the pan.
    private var closes: Date?
    private var say: String?
    /// When a button last became another one.
    private var turned = Date.distantPast
    private var next: Go?

    /// `pal` is whose loo you came in to. Without one it's yours, and `kind` is what you dropped. `people` are the others in
    /// it, as the server sends them, `pals` is how many you tell, and `name` is yours. With nothing given at all, it's yours
    /// with made-up pals, and `/loo?people=12` makes that many.
    init(given: Value, now: Date) {
        host = given["pal"]?.text
        drop = given["drop"]?.text
        name = given == .nothing ? "Sam" : given["name"]?.text
        pals = given["pals"]?.number.flatMap { Int(exactly: $0) } ?? (given == .nothing ? 2 : 0)
        let others = given == .nothing ? Self.madeUp : given["people"].flatMap { try? JSONDecoder().decode([PlayPerson].self, from: JSONEncoder().encode($0)) } ?? []
        let seat = (0...).first { free in !others.contains { $0.seat == free } } ?? 0
        (you, room) = (seat, "\(now.timeIntervalSince1970)")
        people = others + [PlayPerson(seat: seat)]
        if host == nil { drop(given == .nothing ? .spicy : Self.kind(given), now: now) }
    }

    private static let madeUp = [
        PlayPerson(seat: 1, hue: 1, poo: true, name: "Maya", kind: .coffee), PlayPerson(seat: 2, hue: 2, name: "Felix"),
        PlayPerson(seat: 3, hue: 3, asleep: true, name: "Priya"), PlayPerson(seat: 4, hue: 4, poo: true, pal: "Maya"),
    ]

    /// You and the four above, then people you don't know.
    private mutating func makeUp(_ count: Int, now: Date) {
        people = people.filter { $0.seat == you } + Self.madeUp + (5..<max(5, count)).map { PlayPerson(seat: $0, hue: $0 % 8, poo: $0 % 3 != 2, pal: $0 % 2 == 1 ? "Felix" : nil) }
        if let kind = me?.kind { drop(kind, now: now) }
    }

    /// One from a newer app is a 💩 here, as it is in a feed.
    private static func kind(_ value: Value) -> PooType { value["kind"]?.text.flatMap(PooType.init(rawValue:)) ?? .goodOl }

    func page(now: Date) -> Node {
        let headline = showing(at: now), message = message(at: now)
        var said = [Node("Heading", "loo-title", ["text": .text(headline?.words ?? title), "level": 2])]
        if !message.isEmpty { said.append(Node("Text", "loo-message", ["text": .text(message)])) }
        // That can be a pal who didn't tell you about their poo, so it never says they're new, a stranger, or can't see you.
        if ending == nil, others.contains(where: { $0.name == nil }) {
            said.append(Node("Text", "loo-hidden", ["text": "Some names are hidden. Only your pals see your name.", "tone": "muted"]))
        }
        let whose = Node("Heading", "loo-whose", ["text": .text(host.map { "\($0)'s loo" } ?? "Your loo"), "level": 1])
        return Node("Stack", "loo", ["gap": "large"], [
            whose,
            faces,
            Node("Stack", "loo-said", ["gap": "small"], said),
            throwing,
            Node("Stack", "loo-buttons", ["gap": "small"], buttons.map { $0.node(isOff: ending != nil) }),
        ])
    }

    func nextChange(after now: Date) -> Date? { [headline?.until, closes].compactMap { $0 }.filter { $0 > now }.min() }

    mutating func passed(now: Date) {
        guard let closes, now >= closes else { return }
        (self.closes, next) = (nil, .back())
    }

    mutating func hear(_ event: Event, now: Date) -> Job? {
        let before = buttons
        switch (event.name, Button(rawValue: event.id)) {
        case ("shown", _): if ending == nil, let count = event.value["people"]?.text.flatMap(Int.init), count <= 99 { makeUp(count, now: now) }
        // It may have turned into this one under your finger.
        case ("press", let button?) where ending == nil && before.contains(button) && now.timeIntervalSince(turned) > 1: press(button, now: now)
        case ("returned", _) where event.id == "metoo":
            // Closed without picking one, it brings nothing.
            if ending == nil, event.value["kind"] != nil, !isPooping || isBrewing { drop(Self.kind(event.value), now: now) }
        case ("scored", _) where ending == nil: if let count = Self.count(event) { say = "\(count) in the loo" }
        case ("news", _) where event.value["drop"]?.text == drop && drop != nil: heard(event.value, now: now)
        case ("full", _) where ending == nil:
            guard let count = Self.count(event) else { break }
            say = "\(count) in the loo!"
            headline = Headline(words: "\(count) in the loo! 🚽", under: message(at: now), until: now.addingTimeInterval(4))
        default: break
        }
        if buttons != before { turned = now }
        return nil
    }

    /// How yours went, or that it waits. That can change more than once.
    private mutating func heard(_ news: Value, now: Date) {
        guard ending == nil, let words = news["told"]?.text else { return }
        if let count = news["pals"]?.number.flatMap({ Int(exactly: $0) }) { pals = count }
        let before = told
        told = words
        if headline?.under == before, showing(at: now) != nil {
            headline?.under = words
        } else if showing(at: now) == nil {
            headline = Headline(words: own, under: words, until: now.addingTimeInterval(5))
        }
        // What hasn't been said yet was that it's on its way.
        say = say != nil && !landed ? "Dropped. \(words)" : words
    }

    mutating func takeNews() -> Value? {
        defer { news = nil }
        return news
    }

    private static func count(_ event: Event) -> Int? { event.value["count"]?.number.flatMap { Int(exactly: $0) } }

    mutating func takeGo() -> Go? {
        defer { next = nil }
        return next
    }

    mutating func takeSay() -> String? {
        defer { say = nil }
        return say
    }

    private mutating func press(_ button: Button, now: Date) {
        switch button {
        case .meToo, .landing: next = .open("metoo", given: .fields(["pals": .number(Double(pals)), "landing": .flag(button == .landing)]))
        case .bye: next = .back()
        case .flush: ending = .flushed
        case .falseAlarm: ending = .falseAlarm
        }
        guard let ending else { return }
        (headline, closes) = (nil, now.addingTimeInterval(1.4))
        say = ending == .flushed ? "Flushed!" : PlayWords.falseAlarm
    }

    /// Yours: the one you opened this with, a "me too", or the 🚨 landing.
    private mutating func drop(_ kind: PooType, now: Date) {
        guard let place = people.firstIndex(where: { $0.seat == you }) else { return }
        landed = isBrewing
        (people[place].kind, people[place].poo) = (kind, kind != .warning)
        if let drop {
            told = pals == 0 ? nil : "Telling your pals…"
            if landed { news = .fields(["drop": .text(drop), "kind": .text(kind.rawValue)]) }
        } else {
            told = landed && pals != 0 ? Self.ended : Self.sent(to: pals)
        }
        say = landed ? told : ["Dropped.", told].compactMap { $0 }.joined(separator: " ")
        let pooping = people.filter { $0.poo && !$0.asleep }.sorted { $0.seat < $1.seat }
        // With one brewing you hear of others who are already at it, but at a pal's you saw them before.
        if pooping.count > 1, !isBrewing || host == nil {
            headline = Headline(words: PlayWords.synced(pooping), under: company, until: now.addingTimeInterval(4))
        } else if host == nil || landed {
            headline = Headline(words: own, under: told ?? "", until: now.addingTimeInterval(5))
        }
    }

    // MARK: Who's here

    private var me: PlayPerson? { people.first { $0.seat == you } }
    private var others: [PlayPerson] { people.filter { $0.seat != you } }
    /// You've dropped, or have one brewing.
    private var isPooping: Bool { me?.kind != nil }
    private var isBrewing: Bool { me.map(PlayWords.isBrewing) ?? false }

    /// You first. Each platform shows as many as fit, and the rest as a number.
    private var faces: Node {
        let all = PlayWords.inOrder(people, you: you)
        return Node("App.Faces", "loo-here", [
            "label": .text(PlayWords.row(all, you: you)), "seats": .list(all.map { "\($0.seat)" }), "names": .list(all.map { $0.seat == you ? "You" : PlayWords.name($0) }),
            "initials": .list(all.map { Self.initials($0.seat == you ? name : $0.name) }), "hues": .list(all.map { "\($0.hue % 8 + 1)" }), "marks": .list(all.map(PlayWords.emoji)),
            "asleep": .list(all.filter(\.asleep).map { "\($0.seat)" }),
        ])
    }

    /// The first letters of the first word and the last, as `OuroAvatarMetrics.initials` has them in today's app.
    private static func initials(_ name: String?) -> String {
        let words = (name ?? "").split(whereSeparator: \.isWhitespace)
        return (words.prefix(1) + words.dropFirst().suffix(1)).compactMap(\.first).map { $0.uppercased() }.joined()
    }

    /// What you throw is often your own kind, or whoever's loo it is until you have one.
    private var throwing: Node {
        let kind = me?.kind ?? people.first { $0.host == true }?.kind ?? .goodOl
        return Node("App.Throwing", "loo-throwing", [
            "label": "Chuck one", "lob": "Get one in the loo", "room": .text(room), "kind": .text(kind.rawValue), "seat": .text("\(you)"), "seats": .list(people.map { "\($0.seat)" }),
            "start": host == nil ? "rain" : "toss", "landed": .flag(landed), "over": .flag(ending != nil),
        ])
    }

    // MARK: What it says

    private func showing(at now: Date) -> Headline? { headline.flatMap { now < $0.until ? $0 : nil } }

    private var company: String { PlayWords.company(people, you: you) }

    private var own: String {
        guard let kind = me?.kind, kind != .warning else { return "Something's brewing… 🚨" }
        return "\(landed ? "It landed" : "Dropped")! \(kind.emoji)"
    }

    /// Your own, and nobody else is in it or can come in: it's still brewing, or nobody was told.
    private var isShut: Bool { host == nil && others.isEmpty && (isBrewing || pals == 0) }

    private var title: String {
        switch ending {
        case .flushed: "Flushed! 🚽"
        case .falseAlarm: PlayWords.falseAlarm
        case nil: isShut ? own : !isPooping && others.isEmpty ? "Just you for now" : company
        }
    }

    private func message(at now: Date) -> String {
        if ending != nil { return "" }
        if host != nil || isShut, let told { return told }
        if let headline = showing(at: now) { return headline.under }
        return !isPooping && others.isEmpty ? "" : PlayWords.doing(people, you: you)
    }

    static let ended = "Your pals can see how it ended."

    static func sent(to pals: Int) -> String {
        switch pals {
        case everyone: "Sent to your pals."
        case 0: "Logged and posted to your feed. Invite pals to share the joy."
        case 1: "Sent to 1 pal."
        default: "Sent to \(pals) pals."
        }
    }

    // MARK: What you can do

    /// Each is always the same button, by its id.
    private enum Button: String {
        case meToo = "loo-me-too", landing = "loo-landing", falseAlarm = "loo-false-alarm", bye = "loo-bye", flush = "loo-flush"

        func node(isOff: Bool) -> Node {
            switch self {
            case .meToo: make("Me too!", "solid", isOff)
            case .landing: make("It's happening!", "solid", isOff)
            case .falseAlarm: make("False alarm", "plain", isOff)
            case .bye: make("Bye!", "plain", isOff)
            case .flush: make("Flush 🚽", "solid", isOff)
            }
        }

        private func make(_ label: Prop, _ variant: Prop, _ isOff: Bool) -> Node { Node("Screen.Button", rawValue, ["label": label, "variant": variant, "size": "lg", "disabled": .flag(isOff)]) }
    }

    private var buttons: [Button] {
        if isBrewing { return [.landing, .falseAlarm] }
        return isPooping ? [.flush] : [.meToo, .bye]
    }
}
