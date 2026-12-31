#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Drop: which kind it is, who gets it, and what they get. You see all three before you send it.
struct Wheel: Page {
    /// What goes in the line: "Sam brought the brass section."
    var name: String
    var pals: [PersonRef]

    private(set) var type = PooType.goodOl
    /// The pals you've picked. Nobody in here means all of them.
    private(set) var chosen: Set<String> = []
    /// How many times you've asked for another line.
    private var rolls = 0
    /// Which line you last sent for each kind, so the next one starts at another.
    private var last: [PooType: Int] = [:]
    private var isChoosing = false
    /// You haven't said how your last one went.
    private var isUnasked = false
    private var go: Go?

    init(name: String, pals: [PersonRef]) { (self.name, self.pals) = (name, pals) }

    /// Made-up pals, until pages read the real ones.
    init(given: Value, now: Date) {
        self.init(name: "Sam", pals: [PersonRef(id: "felix", name: "Felix"), PersonRef(id: "maya", name: "Maya")])
    }

    // MARK: What happens

    mutating func hear(_ event: Event, now: Date) -> Job? {
        switch (event.name, event.id) {
        case ("returned", "how"): isUnasked = false
        case ("press", "drop-choose"): isChoosing.toggle()
        case ("press", "drop-pal-all"): chosen = []
        case ("press", "drop-another"): rolls += 1
        case ("press", "drop-send"): send(type)
        case ("press", "drop-brewing"): send(.warning)
        case ("press", "drop-how"): go = .open("how")
        case ("press", let id):
            if let kind = PooType.onTheWheel.first(where: { Self.id($0) == id }) { type = kind }
            // Unpicking the last one is all of them again.
            if let pal = pals.first(where: { Self.id($0) == id }) { chosen.formSymmetricDifference([pal.id]) }
        default: break
        }
        return nil
    }

    /// It opens your loo, with the next one back at all your pals and another line.
    private mutating func send(_ kind: PooType) {
        // A 🚨 has lines of its own, so the one on the page hasn't gone, and there's nothing to ask about yet.
        if kind != .warning { (last[kind], isUnasked) = (line, true) }
        (chosen, rolls, isChoosing) = ([], 0, false)
        go = .open("loo", given: .fields(["type": .text(kind.rawValue)]))
    }

    mutating func takeGo() -> Go? {
        defer { go = nil }
        return go
    }

    // MARK: The page

    /// Which of our lines the page shows.
    private var line: Int { ((last[type] == 0 ? 1 : 0) + rolls) % max(1, Says.count(for: type)) }

    private var told: [PersonRef] { chosen.isEmpty ? pals : pals.filter { chosen.contains($0.id) } }

    private var who: String {
        if pals.isEmpty { return "No pals yet. It still goes in your log." }
        return "To \(chosen.isEmpty && pals.count > 1 ? "all \(pals.count) pals" : names(told))"
    }

    func page(now: Date) -> Node {
        let kinds = PooType.onTheWheel.map { kind in
            button(Self.id(kind), "\(kind.emoji) \(kind.name)", ["variant": kind == type ? "solid" : "outline", "size": "sm"])
        }
        return Node("Stack", "drop", ["gap": "medium"], [
            Node("Heading", "drop-title", ["text": "Poopalz", "level": 1]),
            Node("Heading", "drop-kind", ["text": "\(type.emoji) \(type.hashtag)", "level": 2]),
            Node("Stack", "drop-kinds", ["direction": "horizontal", "gap": "small"], kinds),
            Node("Text", "drop-who", ["text": .text(who), "tone": "muted"]),
        ] + choosing + says + [
            button("drop-send", pals.isEmpty ? "Log it" : "Send", ["size": "lg"]),
            button("drop-brewing", "One brewing? \(warns) 🚨", ["variant": "soft"]),
        ] + (isUnasked ? [button("drop-how", "How was your last one?", ["variant": "plain"])] : []))
    }

    /// With one pal there's nobody else to pick.
    private var choosing: [Node] {
        guard pals.count > 1 else { return [] }
        let toggle = button("drop-choose", isChoosing ? "Done" : "Pick who gets it", ["variant": "outline", "size": "sm"])
        guard isChoosing else { return [toggle] }
        func row(_ id: String, _ name: String, _ isOn: Bool) -> Node { button(id, isOn ? "✓ \(name)" : name, ["variant": isOn ? "solid" : "outline"]) }
        return [Node("Card", "drop-pals", [:], [
            Node("Heading", "drop-pals-title", ["text": "Who do you want to tell?", "level": 3]),
            row("drop-pal-all", "All pals", chosen.isEmpty),
        ] + pals.map { row(Self.id($0), $0.name, chosen.contains($0.id)) } + [
            Node("Text", "drop-privacy", ["text": "This sends the poo, not your private details. Poopalz can't read those.", "tone": "muted"]),
            toggle,
        ])]
    }

    private var says: [Node] {
        guard !pals.isEmpty else { return [] }
        return [
            Node("Text", "drop-line", ["text": "“\(Says.line(line, for: type, name: name))”"]),
            button("drop-another", "🎲 Another line", ["variant": "soft", "size": "sm"]),
        ]
    }

    private var warns: String {
        if pals.isEmpty { return "Log it" }
        return told.count == 1 ? "Warn \(told[0].name)" : "Warn them"
    }

    private func button(_ id: String, _ label: String, _ props: [String: Prop]) -> Node {
        Node("Screen.Button", id, props.merging(["label": .text(label)]) { $1 })
    }

    private static func id(_ kind: PooType) -> String { "drop-kind-\(kind.rawValue)" }
    private static func id(_ pal: PersonRef) -> String { "drop-pal-\(pal.id)" }
}

/// Such as "Felix and Maya", or "Felix, Maya, and 3 more".
private func names(_ people: [PersonRef]) -> String {
    let all = people.count > 3 ? people.prefix(2).map(\.name) + ["\(people.count - 2) more"] : people.map(\.name)
    return all.count < 3 ? all.joined(separator: " and ") : "\(all.dropLast().joined(separator: ", ")), and \(all[all.count - 1])"
}
