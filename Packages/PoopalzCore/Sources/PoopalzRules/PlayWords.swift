/// Somebody in the loo, as this phone may see them.
public struct PlayPerson: Codable, Sendable, Equatable, Identifiable {
    public var seat: Int
    /// 0 to 7, one of Ouro's avatar colours.
    public var hue: Int
    /// They're pooping. If not, they came in to keep somebody company.
    public var poo: Bool
    /// Their phone has gone, but their place is kept.
    public var asleep: Bool
    /// Only if they're your pal.
    public var name: String?
    /// What they dropped, if you were told.
    public var kind: PooType?
    /// The picture they drew of it.
    public var picture: String?
    /// The pal of yours they came through, for somebody you don't know.
    public var pal: String?
    /// The pal you came to see after they'd flushed: they're back.
    public var host: Bool?
    public var id: Int { seat }

    public init(seat: Int, hue: Int = 0, poo: Bool = false, asleep: Bool = false, name: String? = nil, kind: PooType? = nil, picture: String? = nil, pal: String? = nil, host: Bool? = nil) {
        (self.seat, self.hue, self.poo, self.asleep, self.name, self.kind, self.picture, self.pal, self.host) = (seat, hue, poo, asleep, name, kind, picture, pal, host)
    }
}

/// What the loo says about who's in it. A name and a kind only ever come from the server for pals who were told.
public enum PlayWords {
    /// "Jordan", "Dana's pal" or "Somebody".
    public static func name(_ person: PlayPerson) -> String { person.name ?? person.pal.map { "\($0)'s pal" } ?? "Somebody" }

    /// What's on their face: what they dropped, a plain one if you weren't told, 🚨 for one that's brewing, or eyes if they only came to look.
    public static func emoji(_ person: PlayPerson) -> String { person.poo ? (person.kind ?? .goodOl).emoji : isBrewing(person) ? PooType.warning.emoji : "👀" }

    public static func isBrewing(_ person: PlayPerson) -> Bool { !person.poo && person.kind == .warning }

    /// You, then people you know, then the rest.
    public static func inOrder(_ people: [PlayPerson], you: Int) -> [PlayPerson] {
        func rank(_ one: PlayPerson) -> Int { one.seat == you ? 0 : one.name != nil ? 1 : one.pal != nil ? 2 : 3 }
        return people.sorted { (rank($0), $0.seat) < (rank($1), $1.seat) }
    }

    /// "Jordan is here!", "Jordan, 2 of Dana's pals and somebody are here!".
    public static func here(_ people: [PlayPerson]) -> String {
        let words = list(people) { $0.name ?? "" }
        return "\(words.prefix(1).uppercased())\(words.dropFirst()) \(areHere(people))"
    }

    /// The pal you came to see had flushed, so they're back.
    public static func areHere(_ people: [PlayPerson]) -> String { people.count > 1 ? "are here!" : people.first?.host == true ? "is back!" : "is here!" }

    /// The whole row, for VoiceOver.
    public static func row(_ people: [PlayPerson], you: Int) -> String {
        "Here: " + list(people.filter { $0.seat != you }, after: ["you"]) { one in
            (one.name ?? "") + (isBrewing(one) ? ", with one brewing" : one.kind.map { ", having \($0.one)" } ?? "") + (one.asleep ? ", phone away" : "")
        }
    }

    private static func list(_ people: [PlayPerson], after first: [String] = [], _ known: (PlayPerson) -> String) -> String {
        let strangers = Dictionary(grouping: people.filter { $0.name == nil }, by: \.pal)
        let through = strangers.keys.compactMap(\.self).sorted().map { pal in strangers[pal]!.count == 1 ? "\(pal)'s pal" : "\(strangers[pal]!.count) of \(pal)'s pals" }
        let rest = strangers[nil]?.count ?? 0
        let all = first + people.filter { $0.name != nil }.map(known) + through + (rest == 0 ? [] : [rest == 1 ? "somebody" : "\(rest) others"])
        return all.count < 3 ? all.joined(separator: " and ") : all.dropLast().joined(separator: ", ") + ", and " + all[all.count - 1]
    }

    /// The moment one more starts.
    public static func synced(_ pooping: [PlayPerson]) -> String {
        switch pooping.count {
        case ...2: return "Poop synced! " + pooping.map(emoji).joined()
        case 3: return "TRIPLE POOP!"
        default:
            let ones = ["", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
            let count = pooping.count, last = ones[count % 10]
            let spelled = switch count {
            case ..<20: ones[count]
            case ..<40: (count < 30 ? "twenty" : "thirty") + (last.isEmpty ? "" : "-\(last)")
            default: "\(count)"
            }
            return "\(spelled.uppercased()) ON THE THRONE!"
        }
    }

    /// Who, in few enough words for the big line: "Jordan", "Jordan and Maya", "Jordan and 4 others".
    public static func few(_ people: [PlayPerson]) -> String {
        let people = inOrder(people, you: -1)
        guard let first = people.first else { return "Nobody" }
        if people.count == 1 { return name(first) }
        if first.name == nil, first.pal == nil { return "\(people.count) people" }
        if people.count == 2, people[1].name != nil { return "\(name(first)) and \(name(people[1]))" }
        return "\(name(first)) and \(people.count - 1) other\(people.count == 2 ? "" : "s")"
    }

    /// Whether you're alone, and if not, who's with you.
    public static func company(_ people: [PlayPerson], you: Int) -> String {
        let others = people.filter { $0.seat != you }
        let awake = others.filter { !$0.asleep }
        if others.isEmpty { return "Just you and your poo" }
        return awake.isEmpty ? "Just you for now" : "\(few(awake)) \(awake.count == 1 ? "is" : "are") in here with you"
    }

    /// What they're doing there, under who they are.
    public static func doing(_ people: [PlayPerson], you: Int) -> String {
        let others = people.filter { $0.seat != you }
        let awake = others.filter { !$0.asleep }
        // The poos have faces, so it says what somebody coming in looks like.
        if others.isEmpty { return "If a pal pops in, you'll see their name up there." }
        if awake.isEmpty { return others.count == 1 ? "\(name(others[0]))'s phone is away 💤" : "Their phones are away 💤" }
        if awake.count == 1, let one = awake.first {
            if one.poo, let me = people.first(where: { $0.seat == you }), me.poo { return synced([me, one]) }
            if one.poo { return one.kind.map { "Having \($0.one) \($0.emoji)" } ?? "Pooping too 💩" }
            return isBrewing(one) ? "Has one brewing 🚨" : one.host == true ? "Back to see you 👀" : "Popped in to keep you company 👀"
        }
        let here = people.filter { !$0.asleep }
        let (pooping, brewing) = (here.filter(\.poo).count, here.filter(isBrewing).count)
        return [(pooping, "pooping"), (brewing, "brewing"), (here.count - pooping - brewing, "watching")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: ", ")
    }

    /// Everybody has gone.
    public static func over(_ lastOut: String?, _ people: [PlayPerson] = []) -> String {
        lastOut == nil && !people.isEmpty && !people.contains(where: \.poo) ? falseAlarm : "\(lastOut ?? "Everybody") is done!"
    }

    public static let falseAlarm = "False alarm! 🚨"
}
