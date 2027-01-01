#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// How'd it go?: what one was like, for your log only. Every tap counts as you make it, and it stays up until you close it.
struct HowItWent: Page {
    /// The poo it's about, as your log has it.
    struct Entry {
        var type = PooType.goodOl
        var at: Date
        /// Whether it went to your pals, or only in your log.
        var isSent = true
        var bristol: BristolType?
        var notices: Set<GutNotice> = []
        var foods: Set<Food> = []
        var earned: [Badge] = []
        /// The pals who can see how it went.
        var shown: Set<String> = []
        /// The pals it never reached, so there's nothing in their feed to show it on.
        var missed: Set<String> = []
    }

    /// From the line under the wheel, or from your log.
    private let asking: Bool
    private(set) var entry: Entry
    private let pals: [PalWhoSees]
    /// Who you last showed one to, for the next one.
    private var innerBowl: Set<String>
    /// What it had when the page opened that isn't asked any more, so it can still be taken off.
    private let old: (notices: [GutNotice], foods: [Food])
    private var isDeleting = false
    private var focus: String?
    private var say: String?
    private var go: Go?

    init(_ entry: Entry, asking: Bool, pals: [PalWhoSees], innerBowl: Set<String> = []) {
        (self.entry, self.asking, self.pals, self.innerBowl) = (entry, asking, pals, innerBowl)
        old = (GutNotice.allCases.filter { entry.notices.contains($0) && !GutNotice.asked.contains($0) }, Food.allCases.filter { entry.foods.contains($0) && !Food.asked.contains($0) })
    }

    /// A made-up one, until pages read the real log. `asking` is false from your log.
    init(given: Value, now: Date) {
        self.init(Entry(at: now.addingTimeInterval(-360)), asking: given["asking"]?.flag ?? true, pals: PalWhoSees.madeUp)
    }

    // MARK: What happens

    mutating func hear(_ event: Event, now: Date) -> Job? {
        switch (event.name, event.id) {
        case ("pick", "how-shapes"):
            guard let type = event.value["option"]?.text.flatMap({ Int($0) }).flatMap(BristolType.init) else { break }
            entry.bristol = entry.bristol == type ? nil : type
        case ("press", "how-bowl-show"): show(innerBowl)
        case ("press", "how-bowl-back"):
            show([])
            focus = innerBowl.isEmpty ? "how-bowl-pick" : "how-bowl-show"
        case ("press", "how-bowl-pick"):
            let picked = seers.isEmpty ? innerBowl : entry.shown
            go = .open("bowl", given: .fields(["pals": .list(pals.map(\.value)), "picked": .list(picked.sorted().map { .text($0) })]))
        case ("returned", "bowl"):
            guard let picked = event.value["shown"]?.list?.compactMap(\.text), !picked.isEmpty else { break }
            (innerBowl, focus) = (Set(picked), "how-bowl-pick")
            show(innerBowl)
        case ("press", "how-delete"): (isDeleting, focus, say) = (true, "how-delete-no", "Delete this poo? \(whatGoes)")
        case ("press", "how-delete-no"): (isDeleting, focus) = (false, "how-delete")
        case ("press", "how-delete-yes"): if isDeleting { go = .back(said: .fields(["deleted": .flag(true)])) }
        case ("press", let id):
            if let notice = (GutNotice.asked + old.notices).first(where: { Self.id($0) == id }) { entry.notices.formSymmetricDifference([notice]) }
            if let food = (Food.asked + old.foods).first(where: { Self.id($0) == id }) { entry.foods.formSymmetricDifference([food]) }
        default: break
        }
        return nil
    }

    /// Whom an earlier try didn't reach says nothing about this one.
    private mutating func show(_ ids: Set<String>) { (entry.shown, entry.missed) = (ids, []) }

    mutating func takeFocus() -> String? {
        defer { focus = nil }
        return focus
    }

    mutating func takeSay() -> String? {
        defer { say = nil }
        return say
    }

    mutating func takeGo() -> Go? {
        defer { go = nil }
        return go
    }

    // MARK: The page

    /// Filled in this much later, you may have eaten since.
    private func isOld(now: Date) -> Bool { now.timeIntervalSince(entry.at) > Self.soon }
    private static let soon: TimeInterval = 7200

    /// The title from your log counts the minutes.
    func nextChange(after now: Date) -> Date? {
        if !asking { return now.addingTimeInterval(60) }
        let old = entry.at.addingTimeInterval(Self.soon + 1)
        return old > now ? old : nil
    }

    func page(now: Date) -> Node {
        Node("Stack", "how", ["gap": "large"], [
            Node("Stack", "how-top", ["direction": "horizontal", "gap": "medium"], [
                Node("Heading", "how-title", ["text": .text(asking ? "How'd it go?" : "\(entry.type.emoji) \(timeAgo(entry.at, now: now, calendar: Self.calendar))"), "level": 1]),
                button("back", "Done", ["size": "sm"]),
            ]),
        ] + badges + [shapes, noticed, ate(now: now)] + bowl + [
            Node("Text", "how-private", ["text": "Your log is private. Poopalz can't read it.", "tone": "muted"]),
            delete,
        ])
    }

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private var badges: [Node] {
        guard asking, !entry.earned.isEmpty else { return [] }
        return [Node("Card", "how-badges", [:], [
            Node("Heading", "how-badges-title", ["text": .text(entry.earned.count == 1 ? "New badge!" : "\(entry.earned.count) new badges!"), "level": 3]),
            Node("Stack", "how-badges-row", ["direction": "horizontal", "gap": "small"], entry.earned.map { Node("Badge", "how-badge-\($0.rawValue)", ["text": .text("\($0.emoji) \($0.name)")]) }),
        ])]
    }

    private var shapes: Node {
        let all = BristolType.allCases
        var props: [String: Prop] = [
            "label": "Which shape?", "options": .list(all.map { "\($0.rawValue)" }), "names": .list(all.map { "Type \($0.rawValue): \($0.summary)" }),
            "drawings": .list(all.map(\.drawing)),
        ]
        if let bristol = entry.bristol { props["chosen"] = .text("\(bristol.rawValue)") }
        let words = entry.bristol.map { "Type \($0.rawValue): \($0.summary.lowercased())" } ?? "1 is hard, 4 is smooth, 7 is watery. Tap the closest."
        return Node("Stack", "how-shape", ["gap": "small"], [Node("App.Shapes", "how-shapes", props), Node("Text", "how-shape-words", ["text": .text(words)])])
    }

    private var noticed: Node {
        let chips = (GutNotice.asked + old.notices).map { toggle(Self.id($0), $0.label, entry.notices.contains($0)) }
        let flag = Node("Text", "how-checked", ["text": "Thanks for noting it. Usually it's nothing serious, but it's worth getting checked. Your Me tab has more.", "tone": "muted"])
        return section("how-noticed", "Notice anything?", chips, entry.notices.contains(where: \.isRedFlag) ? [flag] : [])
    }

    private func ate(now: Date) -> Node {
        section("how-ate", isOld(now: now) ? "What'd you have the day before?" : "What've you had since yesterday?",
                (Food.asked + old.foods).map { toggle(Self.id($0), "\($0.emoji) \($0.label)", entry.foods.contains($0)) })
    }

    private func section(_ id: String, _ title: Prop, _ chips: [Node], _ more: [Node] = []) -> Node {
        Node("Stack", id, ["gap": "small"], [
            Node("Heading", "\(id)-title", ["text": title, "level": 3]), Node("Stack", "\(id)-chips", ["direction": "horizontal", "gap": "small"], chips),
        ] + more)
    }

    private func toggle(_ id: String, _ label: String, _ isOn: Bool) -> Node {
        button(id, isOn ? "✓ \(label)" : label, ["variant": isOn ? "solid" : "outline", "size": "sm"])
    }

    // MARK: Who sees it

    private func people(_ ids: Set<String>) -> [PersonRef] { pals.map(\.person).filter { ids.contains($0.id) } }
    private var seers: [PersonRef] { people(entry.shown) }

    private var bowl: [Node] {
        guard entry.isSent, !pals.isEmpty else { return [] }
        let usual = people(innerBowl)
        let buttons: [Node] = if !seers.isEmpty {
            [button("how-bowl-pick", "🥣 Shown to \(names(seers))", [:]), button("how-bowl-back", "Take it back", ["variant": "plain", "size": "sm"])]
        } else if usual.isEmpty {
            [button("how-bowl-pick", "🥣 Pick who…", ["variant": "soft"])]
        } else {
            [button("how-bowl-show", "🥣 Show \(names(usual))", ["variant": "soft"]), button("how-bowl-pick", "Change", ["variant": "plain", "size": "sm"])]
        }
        return [Node("Stack", "how-bowl", ["gap": "small"], [
            Node("Heading", "how-bowl-title", ["text": "Show a pal how it went", "level": 3]),
            Node("Stack", "how-bowl-buttons", ["direction": "horizontal", "gap": "small"], buttons),
            Node("Text", "how-bowl-words", ["text": .text(whatTheySee), "tone": "muted"]),
        ])]
    }

    private var whatTheySee: String {
        let missed = people(entry.missed)
        if !missed.isEmpty { return "This poo never went to \(names(missed)), so there's nothing in their feed to show it on." }
        if seers.isEmpty { return "Just this poo. They get one ping and see what you tapped here, never your picture or what you typed. Come back here to take it back." }
        if entry.bristol == nil, entry.notices.isEmpty, entry.foods.isEmpty { return "There's nothing to see until you fill something in." }
        return "\(names(seers)) can see what you tapped, and any changes, in the feed. Never your picture or what you typed."
    }

    // MARK: Deleting it

    private var whatGoes: String {
        [
            entry.isSent ? "It goes from your log and your pals' feeds, reactions and all." : "It goes from your log, on all your phones.",
            entry.earned.isEmpty ? nil : "The badge it earned goes too.",
            entry.isSent ? "A notification they already got stays on their phone." : nil,
        ].compactMap(\.self).joined(separator: " ")
    }

    /// The question is on the page until every kit draws `Screen.ConfirmDialog`.
    private var delete: Node {
        guard isDeleting else { return button("how-delete", "Delete this poo", ["tone": "destructive", "variant": "plain", "size": "sm"]) }
        return Node("Card", "how-deleting", [:], [
            Node("Heading", "how-deleting-title", ["text": "Delete this poo?", "level": 3]),
            Node("Text", "how-deleting-words", ["text": .text(whatGoes)]),
            button("how-delete-yes", "Delete poo", ["tone": "destructive"]),
            button("how-delete-no", "Keep it", ["variant": "outline"]),
        ])
    }

    private static func id(_ notice: GutNotice) -> String { "how-notice-\(notice.rawValue)" }
    private static func id(_ food: Food) -> String { "how-food-\(food.rawValue)" }
}

/// A pal, and whether their Poopalz can open what you show them. One on an older app has no key to lock it for.
struct PalWhoSees: Equatable {
    var person: PersonRef
    var opens = true

    static let madeUp = [
        PalWhoSees(person: PersonRef(id: "felix", name: "Felix", handle: "felix")), PalWhoSees(person: PersonRef(id: "maya", name: "Maya", handle: "maya")),
        PalWhoSees(person: PersonRef(id: "priya", name: "Priya", handle: "priya"), opens: false),
    ]
}

extension PalWhoSees {
    /// How one page hands them to another.
    var value: Value {
        .fields(["id": .text(person.id), "name": .text(person.name), "handle": person.handle.map { .text($0) } ?? .nothing, "opens": .flag(opens)])
    }

    init?(_ value: Value) {
        guard let id = value["id"]?.text, let name = value["name"]?.text else { return nil }
        self.init(person: PersonRef(id: id, name: name, handle: value["handle"]?.text), opens: value["opens"]?.flag ?? false)
    }
}

extension InnerBowlPicker { static var link: String { "bowl" } }

/// Who can see this one?: it goes back saying who is `shown` how it went, or nothing when you change your mind.
struct InnerBowlPicker: Page {
    private let pals: [PalWhoSees]
    private var picked: Set<String>
    private var go: Go?

    init(given: Value, now: Date) {
        let pals = given["pals"]?.list?.compactMap(PalWhoSees.init) ?? PalWhoSees.madeUp
        self.pals = pals
        picked = Set((given["picked"]?.list ?? []).compactMap(\.text)).intersection(pals.filter(\.opens).map(\.person.id))
    }

    mutating func hear(_ event: Event, now: Date) -> Job? {
        guard event.name == "press" else { return nil }
        if let pal = pals.first(where: { $0.opens && Self.id($0) == event.id }) { picked.formSymmetricDifference([pal.person.id]) }
        if event.id == "bowl-show", !picked.isEmpty {
            go = .back(said: .fields(["shown": .list(pals.map(\.person.id).filter(picked.contains).map { .text($0) })]))
        }
        return nil
    }

    mutating func takeGo() -> Go? {
        defer { go = nil }
        return go
    }

    func page(now: Date) -> Node {
        Node("Stack", "bowl", ["gap": "medium"], [
            Node("Heading", "bowl-title", ["text": "Who can see this one?", "level": 1]),
        ] + pals.map(row) + [
            Node("Text", "bowl-words", ["text": "Just this poo: everything you tapped for it, and any changes. The ping won't say what's in it, and nobody sees who else you picked.", "tone": "muted"]),
            button("bowl-show", "Show them", ["size": "lg", "disabled": .flag(picked.isEmpty)]),
            button("back", "Never mind", ["variant": "plain"]),
        ])
    }

    /// Words, not a faded button, for a pal who can't open it: the reason has to be readable.
    private func row(_ pal: PalWhoSees) -> Node {
        let name = pal.person.name + (pal.person.handle.map { " (@\($0))" } ?? ""), isOn = picked.contains(pal.person.id)
        guard pal.opens else { return Node("Text", Self.id(pal), ["text": .text("\(name): Their Poopalz can't open this yet"), "tone": "muted"]) }
        return button(Self.id(pal), isOn ? "✓ \(name)" : name, ["variant": isOn ? "solid" : "outline"])
    }

    private static func id(_ pal: PalWhoSees) -> String { "bowl-pal-\(pal.person.id)" }
}

private func button(_ id: String, _ label: String, _ props: [String: Prop]) -> Node {
    Node("Screen.Button", id, props.merging(["label": .text(label)]) { $1 })
}
