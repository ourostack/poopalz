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
    private var people: [PlayPerson]
    /// How many pals you tell.
    private let pals: Int
    /// How yours went: what your pals were told.
    private var told: String?
    /// Yours was brewing first.
    private var landed = false
    /// The big line says this first, for a moment.
    private var headline: Headline?
    private var ending: Ending?
    /// When a button last became another one.
    private var turned = Date.distantPast
    private var next: Go?

    /// `pal` is whose loo you came in to. Without one it's yours, and `kind` is what you dropped. `people` are the others in
    /// it, as the server sends them, and `pals` is how many you tell. With nothing given at all, it's yours with made-up pals.
    init(given: Value, now: Date) {
        host = given["pal"]?.text
        pals = given["pals"]?.number.flatMap { Int(exactly: $0) } ?? (given == .nothing ? 2 : 0)
        let others = given == .nothing ? Self.madeUp : given["people"].flatMap { try? JSONDecoder().decode([PlayPerson].self, from: JSONEncoder().encode($0)) } ?? []
        let seat = (0...).first { free in !others.contains { $0.seat == free } } ?? 0
        you = seat
        people = others + [PlayPerson(seat: seat)]
        if host == nil { drop(given == .nothing ? .spicy : Self.kind(given), now: now) }
    }

    private static let madeUp = [
        PlayPerson(seat: 1, hue: 1, poo: true, name: "Maya", kind: .coffee), PlayPerson(seat: 2, hue: 2, name: "Felix"),
        PlayPerson(seat: 3, hue: 3, asleep: true, name: "Priya"), PlayPerson(seat: 4, hue: 4, poo: true, pal: "Maya"),
    ]

    /// One from a newer app is a 💩 here, as it is in a feed.
    private static func kind(_ value: Value) -> PooType { value["kind"]?.text.flatMap(PooType.init(rawValue:)) ?? .goodOl }

    func page(now: Date) -> Node {
        let headline = showing(at: now), message = message(at: now)
        var said = [Node("Heading", "loo-title", ["text": .text(headline?.words ?? title), "level": 1])]
        if !message.isEmpty { said.append(Node("Text", "loo-message", ["text": .text(message)])) }
        // That can be a pal who didn't tell you about their poo, so it never says they're new, a stranger, or can't see you.
        if ending == nil, others.contains(where: { $0.name == nil }) {
            said.append(Node("Text", "loo-hidden", ["text": "Some names are hidden. Only your pals see your name.", "tone": "muted"]))
        }
        let whose = Node("Text", "loo-whose", ["text": .text(host.map { "\($0)'s loo" } ?? "Your loo"), "tone": "muted"])
        // You've gone, so who's in it is no longer yours to see.
        let here = ending == nil ? [Node("Stack", "loo-here", ["direction": "horizontal", "gap": "small"], faces)] : []
        return Node("Stack", "loo", ["gap": "large"], [whose] + here + [
            Node("Stack", "loo-said", ["gap": "small"], said),
            Node("Stack", "loo-buttons", ["gap": "small"], buttons.map(\.node)),
        ])
    }

    func nextChange(after now: Date) -> Date? { headline.flatMap { $0.until > now ? $0.until : nil } }

    mutating func hear(_ event: Event, now: Date) -> Job? {
        let before = buttons
        switch (event.name, Button(rawValue: event.id)) {
        // It may have turned into this one under your finger.
        case ("press", let button?) where before.contains(button) && now.timeIntervalSince(turned) > 1: press(button)
        case ("returned", _) where event.id == "metoo":
            // Closed without picking one, it brings nothing.
            if ending == nil, event.value["kind"] != nil, !isPooping || isBrewing { drop(Self.kind(event.value), now: now) }
        default: break
        }
        if buttons != before { turned = now }
        return nil
    }

    mutating func takeGo() -> Go? {
        defer { next = nil }
        return next
    }

    private mutating func press(_ button: Button) {
        switch button {
        case .meToo, .landing: next = .open("metoo", given: .fields(["pals": .number(Double(pals)), "landing": .flag(button == .landing)]))
        case .bye, .done: next = .back()
        case .flush: ending = .flushed
        case .falseAlarm: ending = .falseAlarm
        }
        if ending != nil { headline = nil }
    }

    /// Yours: the one you opened this with, a "me too", or the 🚨 landing.
    private mutating func drop(_ kind: PooType, now: Date) {
        guard let place = people.firstIndex(where: { $0.seat == you }) else { return }
        landed = isBrewing
        (people[place].kind, people[place].poo) = (kind, kind != .warning)
        told = landed && pals > 0 ? "Your pals can see how it ended." : Self.sent(to: pals)
        let pooping = people.filter { $0.poo && !$0.asleep }.sorted { $0.seat < $1.seat }
        if !isBrewing, pooping.count > 1 {
            headline = Headline(words: PlayWords.synced(pooping), under: company, until: now.addingTimeInterval(4))
        } else if host == nil || landed {
            // Whoever is in there with you is said from the first moment.
            headline = Headline(words: own, under: others.isEmpty ? told ?? "" : company, until: now.addingTimeInterval(5))
        }
    }

    // MARK: Who's here

    private var me: PlayPerson? { people.first { $0.seat == you } }
    private var others: [PlayPerson] { people.filter { $0.seat != you } }
    /// You've dropped, or have one brewing.
    private var isPooping: Bool { me?.kind != nil }
    private var isBrewing: Bool { me.map(PlayWords.isBrewing) ?? false }

    /// You first. With a crowd, the rest are a number.
    private var faces: [Node] {
        let all = PlayWords.inOrder(people, you: you), most = 8
        let shown = all.count > most ? Array(all.prefix(most - 1)) : all
        let each = shown.map { one in
            Node("Badge", "loo-face-\(one.seat)", ["text": .text("\(PlayWords.emoji(one)) \(one.seat == you ? "You" : PlayWords.name(one))\(one.asleep ? " 💤" : "")")])
        }
        return each + (shown.count < all.count ? [Node("Badge", "loo-more", ["text": "+\(all.count - shown.count)"])] : [])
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

    private static func sent(to pals: Int) -> String {
        switch pals {
        case 0: "Logged and posted to your feed. Invite pals to share the joy."
        case 1: "Sent to 1 pal."
        default: "Sent to \(pals) pals."
        }
    }

    // MARK: What you can do

    /// Each is always the same button, by its id.
    private enum Button: String {
        case meToo = "loo-me-too", landing = "loo-landing", falseAlarm = "loo-false-alarm", bye = "loo-bye", flush = "loo-flush", done = "loo-done"

        var node: Node {
            switch self {
            case .meToo: make("Me too!", "solid")
            case .landing: make("It's happening!", "solid")
            case .falseAlarm: make("False alarm", "plain")
            case .bye: make("Bye!", "plain")
            case .flush: make("Flush 🚽", "solid")
            case .done: make("Done", "solid")
            }
        }

        private func make(_ label: Prop, _ variant: Prop) -> Node { Node("Screen.Button", rawValue, ["label": label, "variant": variant, "size": "lg"]) }
    }

    private var buttons: [Button] {
        if ending != nil { return [.done] }
        if isBrewing { return [.landing, .falseAlarm] }
        return isPooping ? [.flush] : [.meToo, .bye]
    }
}
